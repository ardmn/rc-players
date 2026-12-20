import RcWireOperations

// How each use of a variable name is checked against the name's first declaration.
extension RemoteWriter {
  /// A float default, matching another as `Float ==` does (0 matches -0) except that NaN matches
  /// NaN of any payload, so a name declared with NaN matches itself.
  struct FloatDefault: Hashable {
    let number: Float

    init(_ number: Float) { self.number = number }

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.number == rhs.number || (lhs.number.isNaN && rhs.number.isNaN)
    }

    /// Every NaN hashes as `Float.nan`; `Float` itself hashes 0 and -0 alike.
    func hash(into hasher: inout Hasher) {
      hasher.combine(number.isNaN ? .nan : number)
    }
  }

  /// Refuses a use of `name` as `declaration` unlike another: a name is one variable, or a host
  /// write could reach only one of them. Declares nothing.
  ///
  /// - Returns: The name's first declaration, which every reader uses: declarations that match
  ///   can still differ, as 0 and -0 do, or two spellings of one text.
  @discardableResult
  func checkVariable(_ name: String, _ declaration: VariableDeclaration)
    throws(RemoteEncodingError) -> VariableDeclaration
  {
    if let first = variableDeclarations[name] {
      guard first == declaration else { throw RemoteEncodingError.conflictingVariable(name: name) }
      return first
    }
    variableDeclarations[name] = declaration
    return declaration
  }

  /// The default float variable `name` holds: the first read's, once `number` is checked against it.
  func floatDefault(_ name: String, _ number: Float) throws(RemoteEncodingError) -> Float {
    guard case .float(let first) = try checkVariable(name, .float(FloatDefault(number))) else {
      throw RemoteEncodingError.conflictingVariable(name: name)
    }
    return first.number
  }

  /// The default text variable `name` holds: the first read's, once `text` is checked against it.
  func textDefault(_ name: String, _ text: String) throws(RemoteEncodingError) -> String {
    guard case .string(let first) = try checkVariable(name, .string(text)) else {
      throw RemoteEncodingError.conflictingVariable(name: name)
    }
    return first
  }

}
