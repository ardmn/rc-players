import Testing

@testable import RcCreation

/// The fields read from type metadata are the ones the compiler laid out: each offset is
/// `MemoryLayout.offset(of:)` of the same stored property, and each type is the declared one.
@Suite struct RemoteTypeLayoutTests {
  @Test(arguments: [
    StoredFieldsCase(
      "a generic struct over a reference-sized argument",
      PaddedPair<String>.self, storedProperties: [\.first, \.second, \.third]),
    StoredFieldsCase(
      "a generic struct over a byte-sized argument",
      PaddedPair<Int8>.self, storedProperties: [\.first, \.second, \.third]),
    StoredFieldsCase(
      "a struct nested in another type", Outer.Inner.self, storedProperties: [\.flag, \.count]),
    StoredFieldsCase(
      "another module's struct, generic over a view and a modifier of this one",
      RemoteModifiedByViewModifier<RemoteText, PaddingModifier>.self,
      storedProperties: [\.content, \.modifier]),
    StoredFieldsCase(
      "a struct whose fields are state, an optional state, a binding and a generic state",
      StateHolder<RemoteString>.self,
      storedProperties: [\.count, \.maybeCount, \.binding, \.generic]),
    StoredFieldsCase("a struct with no fields", EmptyStruct.self, storedProperties: []),
  ])
  func storedFieldsMatchTheCompiler(_ layout: StoredFieldsCase) {
    let read = RemoteTypeLayout.storedFields(of: layout.structType)

    #expect(read.map { Optional($0.offset) } == layout.offsets)
    #expect(read.map { $0.type.map(ObjectIdentifier.init) } == layout.fieldTypes)
  }

  /// SwiftUI reads stored properties of structs only.
  @Test(arguments: [ReferenceType.self, Either.self, (Int, Int).self] as [Any.Type])
  func onlyStructsHaveStoredFields(type: Any.Type) {
    #expect(RemoteTypeLayout.storedFields(of: type).isEmpty)
  }
}

/// A struct type, and the offsets and types of its stored properties as the compiler lays them out.
struct StoredFieldsCase: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let structType: Any.Type
  /// `nil` where the compiler gives no offset, which no read offset equals.
  let offsets: [Int?]
  let fieldTypes: [ObjectIdentifier?]

  init<Value>(
    _ testDescription: String, _ structType: Value.Type,
    storedProperties: [PartialKeyPath<Value>]
  ) {
    (self.testDescription, self.structType) = (testDescription, structType)
    offsets = storedProperties.map { MemoryLayout<Value>.offset(of: $0) }
    fieldTypes = storedProperties.map { ObjectIdentifier(type(of: $0).valueType) }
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

/// A modifier with a stored property, so the modified view's fields have nonzero sizes.
private struct PaddingModifier: RemoteViewModifier {
  let amount: RemoteFloat

  func body(content: Content) -> some RemoteView { content.padding(amount) }
}

private struct StateHolder<Value: RemoteBindingValue> {
  let count: RemoteState<RemoteInt>
  let maybeCount: RemoteState<RemoteInt>?
  let binding: RemoteBinding<RemoteBool>
  let generic: RemoteState<Value>
}

private final class ReferenceType {}

private enum Either {
  case left(Int)
  case right(String)
}
