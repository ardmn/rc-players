import Foundation
import RcCreation
import Testing

private let names = ["Rome", "Oslo"]

/// What ``names`` look like through a client's own initializer, which reverses them.
private let osloThenRome = RemoteVStack {
  RemoteText("Oslo")
  RemoteText("Rome")
}

/// A client's protocol whose `id:` initializer has the client's own implementation.
private protocol ReversedRepeating: RemoteStackContent {
  associatedtype Content: RemoteStackContent

  init<Data: Sequence>(_ data: Data, @RemoteViewBuilder content: (Data.Element) -> Content)
  init<Data: Sequence, ID: Hashable>(
    _ data: Data, id: KeyPath<Data.Element, ID>,
    @RemoteViewBuilder content: (Data.Element) -> Content)
}

extension ReversedRepeating {
  init<Data: Sequence, ID: Hashable>(
    _ data: Data, id _: KeyPath<Data.Element, ID>,
    @RemoteViewBuilder content: (Data.Element) -> Content
  ) {
    self.init(data.reversed(), content: content)
  }
}

extension RemoteForEach: ReversedRepeating {}

/// A client's own initializer of the same shape, disfavoured too. File-private, so that the other
/// tests still call RcCreation's.
extension RemoteForEach {
  @_disfavoredOverload
  fileprivate init<Data: RandomAccessCollection, ID: Hashable>(
    _ data: Data, id _: KeyPath<Data.Element, ID>,
    @RemoteViewBuilder content: (Data.Element) -> Content
  ) {
    self.init(data.reversed(), content: content)
  }
}

/// A client's declarations keep their meaning beside RcCreation's `id:` initializer.
@Suite struct RemoteForEachClientTests {
  private static func repeated<Repeated: ReversedRepeating>(_: Repeated.Type) -> Repeated
  where Repeated.Content == RemoteText {
    Repeated(names, id: \.self) { RemoteText($0) }
  }

  @Test func aClientProtocolKeepsItsOwnImplementation() throws {
    let repeated = RemoteVStack { Self.repeated(RemoteForEach<RemoteText>.self) }

    #expect(try document(repeated) == document(osloThenRome))
  }

  @Test func aClientInitializerOfTheSameShapeIsChosen() throws {
    let repeated = RemoteVStack {
      RemoteForEach(names, id: \.self) { RemoteText($0) }
    }

    #expect(try document(repeated) == document(osloThenRome))
  }
}

/// The bytes of a document showing `content`.
private func document(_ content: some RemoteView) throws -> Data {
  // Any size: nothing here depends on it.
  let side = 200.0
  return try RemoteDocument(width: side, height: side) { content }.encodedData()
}
