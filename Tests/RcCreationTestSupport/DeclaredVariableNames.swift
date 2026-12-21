import RcWireOperations

/// The variable names a written document declares: a name a fold removed is not among them, and
/// the player refuses a host write to it.
public enum DeclaredVariableNames {
  public static func names(in document: [UInt8]) throws -> Set<String> {
    Set(
      try WireDocument.load(from: document).operations.compactMap { operation in
        if case .namedVariable(let variable) = operation { variable.name } else { nil }
      })
  }
}
