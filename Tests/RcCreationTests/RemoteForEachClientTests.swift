import RcCreation
import Testing

private let names = ["Rome", "Oslo"]

extension RemoteForEach {
  /// A client's own initializer in SwiftUI's spelling, which reverses the data.
  fileprivate init<Data: Sequence, ID: Hashable>(
    _ data: Data, id _: KeyPath<Data.Element, ID>,
    @RemoteViewBuilder content: (Data.Element) -> Content
  ) {
    self.init(data.reversed(), content: content)
  }
}

/// RcCreation's `id:` initializer gives way to a client's own.
@Suite struct RemoteForEachClientTests {
  @Test func aClientInitializerIsPreferred() throws {
    let repeated = RemoteVStack { RemoteForEach(names, id: \.self) { RemoteText($0) } }
    let osloThenRome = RemoteVStack {
      RemoteText("Oslo")
      RemoteText("Rome")
    }

    #expect(try documentBytes(repeated) == documentBytes(osloThenRome))
  }
}
