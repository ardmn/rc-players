import Foundation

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
    stateLock.lock()
    defer { stateLock.unlock() }
    var written: [(name: String, value: NativeSwiftNamedValue)] = []
    for (name, variable) in namedVariableDeclarations.variables.sorted(by: { $0.key < $1.key }) {
      let variableID = variable.id
      switch variable.type {
      case NativeSwiftNamedVariableType.int:
        if state.walk.writtenIntegerAndTextIDs.contains(variableID)
          || state.walk.writtenFloatIDs.contains(variableID),
          let integer = state.walk.tables.integers[variableID]
        {
          let carriedFloat =
            state.walk.writtenFloatIDs.contains(variableID)
            ? state.walk.tables.floats[variableID] : nil
          written.append((name, .integer(integer, float: carriedFloat)))
        }
      case NativeSwiftNamedVariableType.float:
        if state.walk.writtenFloatIDs.contains(variableID),
          let float = state.walk.tables.floats[variableID]
        {
          written.append((name, .float(float)))
        }
      case NativeSwiftNamedVariableType.string:
        if state.walk.writtenIntegerAndTextIDs.contains(variableID),
          let text = state.walk.tables.texts[variableID]
        {
          written.append((name, .text(text)))
        }
      case NativeSwiftNamedVariableType.color:
        // Only a host writes a colour by name; the document's own are restored by its bytes.
        if state.walk.hostSetColors.contains(variableID),
          let argb = state.walk.tables.colors[variableID]
        {
          written.append((name, .color(argb)))
        }
      case NativeSwiftNamedVariableType.long:
        if let long = state.walk.longOverrides[variableID] { written.append((name, .long(long))) }
      case NativeSwiftNamedVariableType.floatArray:
        if let array = state.walk.floatArrayOverrides[variableID] {
          written.append((name, .floatArray(array)))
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
  public func restoreNamedValue(_ value: NativeSwiftNamedValue, forDeclaredName name: String)
    -> Bool
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariableDeclarations.variables[name] else { return false }
    return write(value, to: variable)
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

    let hostValue =
      if case .text(let text) = value {
        NativeSwiftNamedValue.text(Self.nativeHostString(text))
      } else { value }
    writeAsHost { store(hostValue, at: variable.id) }
    invalidateResolution()
    return true
  }

  /// `RcPlayerState.setNamedValue`: holds until the document writes it; claims a system id.
  private func store(_ value: NativeSwiftNamedValue, at variableID: Int) {
    switch value {
    case .float(let float):
      state.walk.setFloat(variableID, float)
      state.walk.writtenFloatIDs.insert(variableID)
    case .text(let text):
      state.walk.setText(variableID, text)
      state.walk.hostTextIDs.insert(variableID)
    case .color(let argb):
      state.walk.tables.colors[variableID] = argb
      state.walk.hostSetColors.insert(variableID)
    case .integer(let integer, let carriedFloat):
      state.walk.writtenIntegerAndTextIDs.insert(variableID)
      state.walk.claimIfSystem(variableID)
      if let carriedFloat {
        // A carried value restores both views exactly as the previous session left them.
        state.walk.endSettleOnFloatOverride(of: variableID, value: carriedFloat)
        state.walk.tables.integers[variableID] = integer
        state.walk.tables.floats[variableID] = carriedFloat
        state.walk.writtenFloatIDs.insert(variableID)
      } else if state.walk.setInteger(variableID, integer) {
        state.walk.writtenFloatIDs.remove(variableID)
      }
    case .long(let long):
      state.walk.longOverrides[variableID] = long
    case .floatArray(let array):
      state.walk.floatArrayOverrides[variableID] = array
    }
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
    writeAsHost {
      state.walk.setFloat(id, value)
      state.walk.writtenFloatIDs.insert(id)
    }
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
  /// a system variable (`RcPlayerState.clearNamedValue`). Document action overrides stay.
  ///
  /// - Returns: Whether `name` is a variable a host can write.
  @discardableResult
  public func clearNamedValue(_ name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name), writeAsHost({ clear(variable) }) else {
      return false
    }

    invalidateResolution()
    return true
  }

  /// Gives `variable` back the document's value; returns whether its type is one a host writes.
  private func clear(_ variable: ParsedNamedVariable) -> Bool {
    let variableID = variable.id
    switch variable.type {
    case NativeSwiftNamedVariableType.float, NativeSwiftNamedVariableType.int:
      // An unclaimed system variable returns to the clock; any other gets its recorded value.
      if NativeSwiftSystemVariables.isSystem(variableID),
        !documentClaimedSystemIDs.contains(variableID)
      {
        state.walk.claimedSystemIDs.remove(variableID)
      } else if variable.type == NativeSwiftNamedVariableType.float {
        state.walk.setFloat(variableID, recordedFloats[variableID] ?? 0)
      } else {
        state.walk.setInteger(variableID, recordedIntegers[variableID] ?? 0)
      }
      state.walk.writtenFloatIDs.remove(variableID)
      state.walk.writtenIntegerAndTextIDs.remove(variableID)
    case NativeSwiftNamedVariableType.string:
      // Drop the override instead of writing the text back, so the document can change it again.
      state.walk.overrideText(
        textID: variableID, text: nil, documentText: document.texts[variableID])
      state.walk.writtenIntegerAndTextIDs.remove(variableID)
      state.walk.hostTextIDs.remove(variableID)
    case NativeSwiftNamedVariableType.color:
      // No longer the host's, so the document's dark palette applies to it again.
      state.walk.tables.colors[variableID] = document.colors[variableID]
      state.walk.hostSetColors.remove(variableID)
    case NativeSwiftNamedVariableType.long:
      state.walk.longOverrides[variableID] = nil
    case NativeSwiftNamedVariableType.floatArray:
      state.walk.floatArrayOverrides[variableID] = nil
    default:
      return false
    }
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
    let text = Self.nativeHostString(value)
    writeAsHost {
      state.walk.setText(property.valueBits, text)
      state.walk.hostTextIDs.insert(property.valueBits)
    }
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
    writeAsHost {
      state.walk.setFloat(targetID, value)
      state.walk.writtenFloatIDs.insert(targetID)
    }
    invalidateResolution()
    return true
  }
}
