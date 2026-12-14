import Testing

@testable import RcCreation

/// The fields and cases read from type metadata are the ones the compiler laid out: each name is the
/// `Mirror` label and each offset is `MemoryLayout.offset(of:)` of the same stored property.
@Suite struct RemoteTypeLayoutTests {
  @Test func emptyStructHasNoFields() {
    let layout = RemoteTypeLayout(of: EmptyStruct.self)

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
    let layout = RemoteTypeLayout(of: StateHolder<RemoteString>.self)

    #expect(
      layout.storedFields?.map { [$0.name: $0.isRemoteState] } == [
        ["count": true], ["maybeCount": false], ["binding": false], ["generic": true],
      ])
  }

  /// The writer replaces a state's storage at the field's own offset, so the storage must be the
  /// wrapper's first stored property whatever its value type.
  @Test(arguments: [RemoteState<RemoteBool>.self, RemoteState<RemoteString>.self] as [Any.Type])
  func stateStorageIsTheWrappersFirstField(wrapper: Any.Type) {
    let first = RemoteTypeLayout(of: wrapper).storedFields?.first

    #expect(first?.name == "storage")
    #expect(first?.offset == 0)
  }

  @Test func classesHaveNoLayout() {
    #expect(RemoteTypeLayout(of: ReferenceType.self).isUnsupported)
  }

  /// Payload cases in tag order, each with its `RemoteState` offsets inside the payload: a lone
  /// state at 0, a tuple's at its element offset; an indirect case's are in its heap box.
  @Test func enumPayloadCasesMatchCompiler() {
    let layout = RemoteTypeLayout(of: CasesWithState<String>.self)
    let mixedStateOffset = MemoryLayout<(Int8, RemoteState<RemoteInt>, String)>.offset(of: \.1)
    let caseNames = [
      CasesWithState<String>.single(Self.zero), .mixed(1, Self.zero, "text"), .boxed(Self.zero),
    ].map { Mirror(reflecting: $0).children.first?.label }

    #expect(layout.enumCases?.map(\.name) == caseNames)
    #expect(layout.enumCases?.map(\.stateOffsets) == [[0], [mixedStateOffset ?? -1], [0]])
    #expect(
      layout.enumCases?.map { $0.boxedPayload?.offset } == [nil, nil, Self.heapObjectHeaderSize])
  }

  /// A heap object's header: its metadata and reference count words (swift/Runtime/HeapObject.h).
  /// A box's payload follows it, rounded up to the payload's alignment, here a pointer's.
  private static let heapObjectHeaderSize = 2 * MemoryLayout<UnsafeRawPointer>.size

  private static let zero = RemoteState(wrappedValue: RemoteInt(0))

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

    let read = RemoteTypeLayout(of: Value.self).storedFields?.map { "\($0.name)@\($0.offset)" }

    #expect(read == compiled, sourceLocation: sourceLocation)
  }
}

extension RemoteTypeLayout {
  fileprivate var storedFields: [RemoteStoredField]? {
    if case .structFields(let fields) = self { fields } else { nil }
  }

  fileprivate var isUnsupported: Bool {
    if case .unsupported = self { true } else { false }
  }

  fileprivate var enumCases: [RemoteEnumCase]? {
    if case .enumCases(let cases) = self { cases } else { nil }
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

/// Payload cases declared after an empty one, so the cases' order is the tag order, not the source.
private enum CasesWithState<Extra> {
  case empty
  case single(RemoteState<RemoteInt>)
  case mixed(Int8, RemoteState<RemoteInt>, Extra)
  indirect case boxed(RemoteState<RemoteInt>)
}
