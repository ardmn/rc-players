import Foundation

/// The previous state of one named float whose tentative frame might be refused.
@_spi(RemoteComposeController)
public struct NativeSwiftNamedFloatCheckpoint: Sendable {
  let session: ObjectIdentifier
  let variableID: Int
  let float: Float?
  let integer: Int?
  let isOverridden: Bool
  let isClaimed: Bool
  let wasWritten: Bool
  let settle: NativeSwiftScrollSettle?
}

/// The producer inputs that determine when a carried editor value may change again.
@_spi(RemoteComposeController)
public struct NativeSwiftEditedTextState: Equatable, Sendable {
  let producerInputs: [Int: NativeSwiftTextProducerInputs]
}

// A host's writes by name, and carrying them into a new session.
extension NativeSwiftDocumentSession {
  /// The value of each named variable a write has set since this session opened — the host's,
  /// or one of the document's own actions — by the name the document declares it under, sorted by
  /// name. A variable only the document's computations fill (a `TextFromFloat` output, an integer
  /// expression) is left out, as is one whose type no host can write; one written back to its
  /// initial value is reported.
  ///
  /// It is what a host carries into a new session over the same document, with
  /// ``restoreNamedValue(_:forDeclaredName:)``, so the new session starts from the newest value
  /// either side wrote rather than from the document's initial ones. An integer carries the float
  /// view a float write gave the same id, which the integer view holds only truncated.
  @_spi(RemoteComposeController)
  public func writtenNamedValues() -> [(name: String, value: NativeSwiftNamedValue)] {
    carriedNamedValues().map { ($0.name, $0.value) }
  }

  /// Carries float ownership and the inputs of edited text's producers when the same document
  /// reopens.
  @_spi(RemoteComposeController)
  public func carriedNamedValues() -> [(
    name: String, value: NativeSwiftNamedValue, overridesFloat: Bool?,
    editedTextState: NativeSwiftEditedTextState?
  )] {
    stateLock.lock()
    defer { stateLock.unlock() }
    var written:
      [(
        name: String, value: NativeSwiftNamedValue, overridesFloat: Bool?,
        editedTextState: NativeSwiftEditedTextState?
      )] = []
    for (name, variable) in namedVariableDeclarations.variables.sorted(by: { $0.key < $1.key }) {
      let variableID = variable.id
      switch variable.type {
      case NativeSwiftNamedVariableType.int:
        if writtenIntegerAndTextIDs.contains(variableID) || writtenFloatIDs.contains(variableID),
          let integer = integers[variableID]
        {
          let carriedFloat = writtenFloatIDs.contains(variableID) ? floats[variableID] : nil
          written.append((name, .integer(integer, float: carriedFloat), nil, nil))
        }
      case NativeSwiftNamedVariableType.float:
        let overridesFloat = overriddenFloats.contains(variableID)
        if overridesFloat || writtenFloatIDs.contains(variableID), let float = floats[variableID] {
          written.append((name, .float(float), overridesFloat, nil))
        }
      case NativeSwiftNamedVariableType.string:
        if writtenIntegerAndTextIDs.contains(variableID), let text = texts[variableID] {
          let editedTextState = editedTextProducerInputs[variableID].map {
            NativeSwiftEditedTextState(producerInputs: $0)
          }
          written.append((name, .text(text), nil, editedTextState))
        }
      case NativeSwiftNamedVariableType.color:
        // Only a host writes a colour by name; the document's own are restored by its bytes.
        if hostSetColors.contains(variableID), let argb = colors[variableID] {
          written.append((name, .color(argb), nil, nil))
        }
      case NativeSwiftNamedVariableType.long:
        if let long = longOverrides[variableID] { written.append((name, .long(long), nil, nil)) }
      case NativeSwiftNamedVariableType.floatArray:
        if let array = floatArrayOverrides[variableID] {
          written.append((name, .floatArray(array), nil, nil))
        }
      default:
        break
      }
    }
    return written
  }

  /// Writes `value` into the named variable the document declares as exactly `name` — no
  /// `USER:` resolution, so a value read by ``writtenNamedValues()`` lands in the variable it came
  /// from even where the document declares both `foo` and `USER:foo`. The value must fit the
  /// variable as a host write must; returns whether it was written.
  @_spi(RemoteComposeController)
  @discardableResult
  public func restoreNamedValue(
    _ value: NativeSwiftNamedValue, forDeclaredName name: String, overridesFloat: Bool? = nil,
    editedTextState: NativeSwiftEditedTextState? = nil
  ) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariableDeclarations.variables[name] else { return false }
    if let overridesFloat, case .float(let float) = value {
      guard NativeSwiftNamedVariableDeclarations.accepts(value, by: variable) else { return false }
      let variableID = variable.id
      if overridesFloat {
        overriddenFloats.insert(variableID)
      } else {
        overriddenFloats.remove(variableID)
      }
      writeFloatClaimingSystem(variableID, float)
      writtenFloatIDs.insert(variableID)
      invalidateResolution()
      return true
    }
    guard write(value, to: variable) else { return false }
    if case .text = value, let editedTextState,
      let writers = document.textInputWriters[variable.id],
      Set(writers.map(\.wireOffset)) == Set(editedTextState.producerInputs.keys)
    {
      editedTextProducerInputs[variable.id] = editedTextState.producerInputs
      hostTextIDs.remove(variable.id)
    }
    return true
  }

  /// `value` in native UTF-8 storage, so the frame budget reads its length and finds it in O(1)
  /// (`NativeOnceChargedStrings`); a bridged `NSString` is copied once here instead.
  private static func nativeHostString(_ value: String) -> String {
    var native = value
    native.makeContiguousUTF8()
    return native
  }

  /// Writes a host's or a carried value into `variable`, once the declarations accept it.
  private func write(_ value: NativeSwiftNamedValue, to variable: ParsedNamedVariable) -> Bool {
    guard NativeSwiftNamedVariableDeclarations.accepts(value, by: variable) else { return false }
    let variableID = variable.id
    switch value {
    case .float(let float):
      guard overrideFloat(variableID, float) else { return true }
    case .text(let text):
      setText(variableID, Self.nativeHostString(text))
      hostTextIDs.insert(variableID)
    case .color(let argb):
      colors[variableID] = argb
      hostSetColors.insert(variableID)
    case .integer(let integer, let carriedFloat):
      writtenIntegerAndTextIDs.insert(variableID)
      claimIfSystem(variableID)
      if let carriedFloat {
        // A carried value restores both views exactly as the previous session left them.
        endSettleOnFloatOverride(of: variableID, value: carriedFloat)
        integers[variableID] = integer
        floats[variableID] = carriedFloat
        writtenFloatIDs.insert(variableID)
      } else if setInteger(variableID, integer) {
        writtenFloatIDs.remove(variableID)
      }
    case .long(let long):
      longOverrides[variableID] = long
    case .floatArray(let array):
      floatArrayOverrides[variableID] = array
    }
    invalidateResolution()
    return true
  }

  @_spi(RemoteComposeController)
  public func namedFloatCheckpoint(_ name: String) -> NativeSwiftNamedFloatCheckpoint? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name),
      variable.type == NativeSwiftNamedVariableType.float
    else { return nil }
    let variableID = variable.id
    return NativeSwiftNamedFloatCheckpoint(
      session: ObjectIdentifier(self), variableID: variableID, float: floats[variableID],
      integer: integers[variableID],
      isOverridden: overriddenFloats.contains(variableID),
      isClaimed: claimedSystemIDs.contains(variableID),
      wasWritten: writtenFloatIDs.contains(variableID), settle: scrollSettles.settle(of: variableID)
    )
  }

  @_spi(RemoteComposeController)
  public func restoreNamedFloat(_ previous: NativeSwiftNamedFloatCheckpoint) {
    precondition(previous.session == ObjectIdentifier(self))
    stateLock.lock()
    defer { stateLock.unlock() }
    let variableID = previous.variableID
    floats[variableID] = previous.float
    integers[variableID] = previous.integer
    if previous.isOverridden {
      overriddenFloats.insert(variableID)
    } else {
      overriddenFloats.remove(variableID)
    }
    if previous.isClaimed {
      claimedSystemIDs.insert(variableID)
    } else {
      claimedSystemIDs.remove(variableID)
    }
    if previous.wasWritten {
      writtenFloatIDs.insert(variableID)
    } else {
      writtenFloatIDs.remove(variableID)
    }
    if let settle = previous.settle {
      scrollSettles.start(settle: settle, of: variableID)
    } else {
      scrollSettles.end(of: variableID)
    }
    invalidateResolution()
  }

  /// The authoring API addresses user values without the wire format's `USER:` prefix. Keep the
  /// wire spelling available too, so hosts can use either form when a document names it explicitly.
  func namedVariable(for name: String) -> ParsedNamedVariable? {
    namedVariableDeclarations.variable(for: name)
  }

  /// Writes one float slot by id, for a gesture that moves a document's own value — a scroll's
  /// offset is addressed by id rather than by name.
  @discardableResult
  public func setFloat(_ value: Float, forID id: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.isFinite else { return false }
    overriddenFloats.remove(id)
    writeFloatClaimingSystem(id, value)
    writtenFloatIDs.insert(id)
    invalidateResolution()
    return true
  }

  public func setFloat(_ value: Float, for name: String) -> Bool {
    setNamedValue(.float(value), for: name)
  }

  public func setString(_ value: String, for name: String) -> Bool {
    setNamedValue(.text(value), for: name)
  }

  public func setColor(_ value: UInt32, for name: String) -> Bool {
    setNamedValue(.color(value), for: name)
  }

  /// Updates a named RemoteInt. RemoteBoolean uses this same wire type, with `0` and `1` standing
  /// for false and true respectively.
  public func setInteger(_ value: Int, for name: String) -> Bool {
    setNamedValue(.integer(value), for: name)
  }

  /// Updates a named long — an instant in epoch milliseconds, which a time attribute reads.
  public func setLong(_ value: Int64, for name: String) -> Bool {
    setNamedValue(.long(value), for: name)
  }

  /// Replaces the list a named float array holds. No more values than a document's float list may
  /// hold; NaN and infinities are valid elements.
  public func setFloatArray(_ values: [Float], for name: String) -> Bool {
    setNamedValue(.floatArray(values), for: name)
  }

  /// Undoes a host's `set*` on `name`, restoring the document's value, or the player's clock for
  /// a system variable (`RcPlayerState.clearNamedValue`).
  ///
  /// - Returns: Whether `name` is a variable a host can write.
  @discardableResult
  public func clearNamedValue(_ name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name) else { return false }
    let variableID = variable.id
    switch variable.type {
    case NativeSwiftNamedVariableType.float, NativeSwiftNamedVariableType.int:
      if variable.type == NativeSwiftNamedVariableType.float {
        overriddenFloats.remove(variableID)
      }
      // An unclaimed system variable returns to the clock; any other gets its recorded value.
      if NativeSwiftSystemVariables.isSystem(variableID),
        !documentClaimedSystemIDs.contains(variableID)
      {
        claimedSystemIDs.remove(variableID)
      } else if variable.type == NativeSwiftNamedVariableType.float {
        setFloat(variableID, recordedFloats[variableID] ?? 0)
      } else {
        setInteger(variableID, recordedIntegers[variableID] ?? 0)
      }
      writtenFloatIDs.remove(variableID)
      writtenIntegerAndTextIDs.remove(variableID)
    case NativeSwiftNamedVariableType.string:
      // Drop the override instead of writing the text back, so the document can change it again.
      overrideText(textID: variableID, text: nil)
      writtenIntegerAndTextIDs.remove(variableID)
      hostTextIDs.remove(variableID)
    case NativeSwiftNamedVariableType.color:
      // No longer the host's, so the document's dark palette applies to it again.
      colors[variableID] = document.colors[variableID]
      hostSetColors.remove(variableID)
    case NativeSwiftNamedVariableType.long:
      longOverrides[variableID] = nil
    case NativeSwiftNamedVariableType.floatArray:
      floatArrayOverrides[variableID] = nil
    default:
      return false
    }
    invalidateResolution()
    return true
  }

  /// A host write by the name a host addresses it with; see `namedVariable(for:)`. An `.integer`
  /// with a float view is refused: only a restore carries one (`restoreNamedValue`).
  @_spi(RemoteComposeController)
  public func setNamedValue(_ value: NativeSwiftNamedValue, for name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    if case .integer(_, .some) = value { return false }
    guard let variable = namedVariable(for: name) else { return false }

    return write(value, to: variable)
  }

  public func returnCustomText(_ value: String, componentID: Int, propertyID: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.utf8.count <= NativeSwiftDocumentDecoder.maximumStringBytes,
      let node = document.nodes[componentID], node.kind == .custom,
      let property = node.custom?.properties.first(where: {
        $0.type == propertyID && $0.dataType == NativeSwiftCustomPropertyType.textReturn
      })
    else { return false }
    setText(property.valueBits, Self.nativeHostString(value))
    hostTextIDs.insert(property.valueBits)
    invalidateResolution()
    return true
  }

  public func returnCustomFloat(_ value: Float, componentID: Int, propertyID: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.isFinite, let node = document.nodes[componentID], node.kind == .custom,
      let property = node.custom?.properties.first(where: {
        $0.type == propertyID && $0.dataType == NativeSwiftCustomPropertyType.floatReturn
      }),
      let targetID = NativeSwiftFloatExpression.referenceID(
        UInt32(bitPattern: Int32(property.valueBits)))
    else { return false }
    writeFloatClaimingSystem(targetID, value)
    writtenFloatIDs.insert(targetID)
    invalidateResolution()
    return true
  }
}
