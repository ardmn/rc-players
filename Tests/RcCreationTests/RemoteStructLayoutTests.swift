import Testing

@testable import RcCreation

/// The fields read from type metadata are the ones the compiler laid out: each name is the
/// `Mirror` label and each offset is `MemoryLayout.offset(of:)` of the same stored property.
@Suite struct RemoteStructLayoutTests {
  @Test func emptyStructHasNoFields() {
    let layout = RemoteStructLayout(of: EmptyStruct.self)

    #expect(layout.storedFields.map(\.isEmpty) == true)
  }

  @Test func genericStructFieldsFollowTheirArgument() {
    expectLayoutMatchesCompiler(
      PaddedPair(first: "text", second: 1, third: "more"),
      storedProperties: [\.first, \.second, \.third])
    expectLayoutMatchesCompiler(
      PaddedPair<Int8>(first: 1, second: 2, third: 3),
      storedProperties: [\.first, \.second, \.third])
  }

  @Test func nestedStructFieldsMatch() {
    expectLayoutMatchesCompiler(
      Outer.Inner(flag: true, count: 1), storedProperties: [\.flag, \.count])
  }

  /// A struct of another module, generic over a view and a modifier of this one.
  @Test func otherModuleStructFieldsMatch() {
    expectLayoutMatchesCompiler(
      RemoteText("A").modifier(PaddingModifier(amount: 1)),
      storedProperties: [\.content, \.modifier])
  }

  /// Only a stored `RemoteState` is one: not an optional of it, nor a binding.
  @Test func onlyStoredRemoteStatesAreState() {
    let layout = RemoteStructLayout(of: StateHolder<RemoteString>.self)

    #expect(
      layout.storedFields?.map { [$0.name: $0.isRemoteState] } == [
        ["count": true], ["maybeCount": false], ["binding": false], ["generic": true],
      ])
  }

  /// The writer replaces a state's storage at the field's own offset, so the storage must be the
  /// wrapper's first stored property whatever its value type.
  @Test(arguments: [RemoteState<RemoteBool>.self, RemoteState<RemoteString>.self] as [Any.Type])
  func stateStorageIsTheWrappersFirstField(wrapper: Any.Type) {
    let first = RemoteStructLayout(of: wrapper).storedFields?.first

    #expect(first?.name == "storage")
    #expect(first?.offset == 0)
  }

  @Test func classesAndEnumsAreNotStructs() {
    #expect(RemoteStructLayout(of: ReferenceType.self).isNotAStruct)
    #expect(RemoteStructLayout(of: Optional<PaddingModifier>.self).isNotAStruct)
  }

  /// Expects the metadata's (name, offset) pairs to be `value`'s `Mirror` labels with the offsets
  /// of `storedProperties`, listed in declaration order.
  private func expectLayoutMatchesCompiler<Value>(
    _ value: Value, storedProperties: [PartialKeyPath<Value>],
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    let compiled = zip(
      Mirror(reflecting: value).children.map(\.label),
      storedProperties.map { MemoryLayout<Value>.offset(of: $0) }
    ).map { "\($0 ?? "?")@\($1 ?? -1)" }

    let read = RemoteStructLayout(of: Value.self).storedFields?.map { "\($0.name)@\($0.offset)" }

    #expect(read == compiled, sourceLocation: sourceLocation)
  }
}

extension RemoteStructLayout {
  fileprivate var storedFields: [RemoteStoredField]? {
    if case .fields(let fields) = self { fields } else { nil }
  }

  fileprivate var isNotAStruct: Bool {
    if case .notAStruct = self { true } else { false }
  }
}

private struct EmptyStruct {}

/// A small field between two of the argument's type, so the offsets depend on the argument.
private struct PaddedPair<Element> {
  let first: Element
  let second: Int8
  let third: Element
}

private enum Outer {
  struct Inner {
    let flag: Bool
    let count: Int
  }
}

/// A modifier with a stored property: a zero-sized field's offset is arbitrary.
private struct PaddingModifier: RemoteViewModifier {
  let amount: RemoteFloat

  func body(content: Content) -> some RemoteView { content.padding(amount) }
}

private struct StateHolder<Value: RemoteSlotValue> {
  let count: RemoteState<RemoteInt>
  let maybeCount: RemoteState<RemoteInt>?
  let binding: RemoteBinding<RemoteBool>
  let generic: RemoteState<Value>
}

private final class ReferenceType {}
