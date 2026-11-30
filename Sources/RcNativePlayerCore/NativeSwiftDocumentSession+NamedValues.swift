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
      let id = variable.id
      switch variable.type {
      case NativeSwiftNamedVariableType.int:
        if writtenIntegerAndTextIDs.contains(id) || writtenFloatIDs.contains(id),
          let value = integers[id]
        {
          let float = writtenFloatIDs.contains(id) ? floats[id] : nil
          written.append((name, .integer(value, float: float)))
        }
      case NativeSwiftNamedVariableType.float:
        if writtenFloatIDs.contains(id), let value = floats[id] {
          written.append((name, .float(value)))
        }
      case NativeSwiftNamedVariableType.string:
        if writtenIntegerAndTextIDs.contains(id), let value = texts[id] {
          written.append((name, .text(value)))
        }
      case NativeSwiftNamedVariableType.color:
        // Only a host writes a colour by name; the document's own are restored by its bytes.
        if hostSetColors.contains(id), let value = colors[id] {
          written.append((name, .color(value)))
        }
      case NativeSwiftNamedVariableType.long:
        if let value = longOverrides[id] { written.append((name, .long(value))) }
      case NativeSwiftNamedVariableType.floatArray:
        if let value = floatArrayOverrides[id] { written.append((name, .floatArray(value))) }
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

  /// Writes a host's or a carried value into `variable`, once the declarations accept it.
  private func write(_ value: NativeSwiftNamedValue, to variable: ParsedNamedVariable) -> Bool {
    guard NativeSwiftNamedVariableDeclarations.accepts(value, by: variable) else { return false }
    let id = variable.id
    // `RcPlayerState.setNamedValue`: the value holds until the document writes the id again, and
    // a write to a system variable claims it from the player's clock.
    switch value {
    case .float(let value):
      setFloat(id, value)
      writtenFloatIDs.insert(id)
    case .text(let value):
      setText(id, value)
    case .color(let argb):
      colors[id] = argb
      hostSetColors.insert(id)
    case .integer(let value, let float):
      writtenIntegerAndTextIDs.insert(id)
      claimIfSystem(id)
      if let float {
        // A carried value restores both views exactly as the previous session left them.
        integers[id] = value
        floats[id] = float
        writtenFloatIDs.insert(id)
      } else if setInteger(id, value) {
        writtenFloatIDs.remove(id)
      }
    case .long(let value):
      longOverrides[id] = value
    case .floatArray(let values):
      floatArrayOverrides[id] = values
    }
    invalidateResolution()
    return true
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
    setFloat(id, value)
    writtenFloatIDs.insert(id)
    invalidateResolution()
    return true
  }

  public func setFloat(_ value: Float, for name: String) -> Bool {
    set(.float(value), for: name)
  }

  public func setString(_ value: String, for name: String) -> Bool {
    set(.text(value), for: name)
  }

  public func setColor(_ value: UInt32, for name: String) -> Bool {
    set(.color(value), for: name)
  }

  /// Updates a named RemoteInt. RemoteBoolean uses this same wire type, with `0` and `1` standing
  /// for false and true respectively.
  public func setInteger(_ value: Int, for name: String) -> Bool {
    set(.integer(value), for: name)
  }

  /// Updates a named long — an instant in epoch milliseconds, which a time attribute reads.
  public func setLong(_ value: Int64, for name: String) -> Bool {
    set(.long(value), for: name)
  }

  /// Replaces the list a named float array holds. The values must be finite, and no more than a
  /// document's float list may hold.
  public func setFloatArray(_ values: [Float], for name: String) -> Bool {
    set(.floatArray(values), for: name)
  }

  /// Restores the named variable `name` to the value the document recorded, discarding the
  /// host's override — the inverse of the `set*` methods, as the Kotlin player's
  /// `clearNamedValue` is. The recorded value is the document's own, never one a host seeded when
  /// the session opened (0 where it recorded none). A named system variable goes back to the
  /// player's clock. A document action's override at the id stays, as Kotlin's clear keeps it.
  ///
  /// Returns whether `name` is a variable a host can write; a name the document does not declare
  /// (or declares as an image) is ignored, and clearing twice changes nothing.
  @discardableResult
  public func clearNamedValue(_ name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name) else { return false }
    let id = variable.id
    switch variable.type {
    case NativeSwiftNamedVariableType.float, NativeSwiftNamedVariableType.int:
      // `RcPlayerState.clearNamedValue`: dropping the claim lets the next resolution load the
      // clock; any other id gets the recorded value through the host's write path.
      if NativeSwiftSystemVariables.isSystem(id), !documentClaimedSystemIDs.contains(id) {
        claimedSystemIDs.remove(id)
      } else if variable.type == NativeSwiftNamedVariableType.float {
        setFloat(id, recordedFloats[id] ?? 0)
      } else {
        setInteger(id, recordedIntegers[id] ?? 0)
      }
      writtenFloatIDs.remove(id)
      writtenIntegerAndTextIDs.remove(id)
    case NativeSwiftNamedVariableType.string:
      // Removing the override, not writing the document's text back: a written-back text would be
      // a fresh override the document could never change again.
      textOverrides[id] = nil
      texts[id] = document.texts[id]
      writtenIntegerAndTextIDs.remove(id)
    case NativeSwiftNamedVariableType.color:
      // No longer the host's, so the document's dark palette applies to it again.
      colors[id] = document.colors[id]
      hostSetColors.remove(id)
    case NativeSwiftNamedVariableType.long:
      longOverrides[id] = nil
    case NativeSwiftNamedVariableType.floatArray:
      floatArrayOverrides[id] = nil
    default:
      return false
    }
    invalidateResolution()
    return true
  }

  /// A host write by the name a host addresses it with; see `namedVariable(for:)`.
  private func set(_ value: NativeSwiftNamedValue, for name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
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
    setText(property.valueBits, value)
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
    setFloat(targetID, value)
    writtenFloatIDs.insert(targetID)
    invalidateResolution()
    return true
  }
}
