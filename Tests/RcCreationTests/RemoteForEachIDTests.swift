import Foundation
import RcCreation
import Testing

private let names = ["Rome", "Oslo"]

/// The column every way of repeating ``names`` writes.
private let romeThenOslo = RemoteVStack {
  RemoteText("Rome")
  RemoteText("Oslo")
}

/// SwiftUI's `ForEach(_:id:content:)`, spelled `RemoteForEach`, writes the views its content makes,
/// one after another, as if they were written by hand.
@Suite struct RemoteForEachIDTests {
  private struct City: Identifiable {
    let id: Int
    let name: String
  }

  private static let cities = [City(id: 1, name: "Rome"), City(id: 2, name: "Oslo")]
  /// A row's explicit gap in points: any length that is not 0.
  private static let rowSpacing = 4.0

  @Test func elementsIdentifiedByThemselvesAreWrittenInOrder() throws {
    let repeated = RemoteVStack {
      RemoteForEach(names, id: \.self) { name in RemoteText(name) }
    }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  @Test func elementsIdentifiedByAPropertyAreWrittenInOrder() throws {
    let byID = RemoteVStack {
      RemoteForEach(Self.cities, id: \.id) { city in RemoteText(city.name) }
    }
    let byNestedID = RemoteVStack {
      RemoteForEach(Self.cities, id: \.self.id) { city in RemoteText(city.name) }
    }

    #expect(try documentBytes(byID) == documentBytes(romeThenOslo))
    #expect(try documentBytes(byNestedID) == documentBytes(romeThenOslo))
  }

  @Test func aStoredKeyPathIsAnID() throws {
    let cityID: KeyPath<City, String> = \.name
    let repeated = RemoteVStack {
      RemoteForEach(Self.cities, id: cityID) { city in RemoteText(city.name) }
    }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  @Test func anEnumeratedArrayGivesEachIndexAndElement() throws {
    let numbered = RemoteVStack {
      RemoteText("0 Rome")
      RemoteText("1 Oslo")
    }
    let byOffset = RemoteVStack {
      RemoteForEach(Array(names.enumerated()), id: \.offset) { index, name in
        RemoteText("\(index) \(name)")
      }
    }
    let byElement = RemoteVStack {
      RemoteForEach(Array(Self.cities.enumerated()), id: \.element.id) { index, city in
        RemoteText("\(index) \(city.name)")
      }
    }

    #expect(try documentBytes(byOffset) == documentBytes(numbered))
    #expect(try documentBytes(byElement) == documentBytes(numbered))
  }

  @Test func tuplesIdentifiedByAFieldAreWrittenInOrder() throws {
    let repeated = RemoteVStack {
      RemoteForEach([(1, "Rome"), (2, "Oslo")], id: \.0) { _, name in RemoteText(name) }
    }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  @Test func aRangeWithAnIDIsWrittenInOrder() throws {
    let repeated = RemoteVStack {
      RemoteForEach(0..<names.count, id: \.self) { index in RemoteText(names[index]) }
    }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  /// SwiftUI calls equal ids undefined. Its `HStack` draws all of `ForEach([1, 1, 2], id: \.self)`,
  /// and draws the first element again for a later one with its id and other content.
  @Test func elementsWithEqualIDsAreEachWritten() throws {
    let sameElements = RemoteVStack {
      RemoteForEach(["Rome", "Rome", "Oslo"], id: \.self) { name in RemoteText(name) }
    }
    let sameElementsByHand = RemoteVStack {
      RemoteText("Rome")
      RemoteText("Rome")
      RemoteText("Oslo")
    }
    let otherContent = RemoteVStack {
      RemoteForEach([City(id: 1, name: "Rome"), City(id: 1, name: "Oslo")], id: \.id) { city in
        RemoteText(city.name)
      }
    }

    #expect(try documentBytes(sameElements) == documentBytes(sameElementsByHand))
    #expect(try documentBytes(otherContent) == documentBytes(romeThenOslo))
  }

  @Test func theIDIsNeverRead() throws {
    let tracked = names.map(TrackedCity.init(name:))

    let repeated = RemoteVStack {
      RemoteForEach(tracked, id: \.recordedName) { city in RemoteText(city.name) }
    }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  private struct TrackedCity {
    let name: String

    var recordedName: String {
      Issue.record("RemoteForEach read an id")
      return name
    }
  }

  @Test func contentIsAFunctionOrATrailingClosure() throws {
    let function = RemoteVStack {
      RemoteForEach(names, id: \.self, content: RemoteText.init)
    }
    let closure = RemoteVStack {
      RemoteForEach(names, id: \.self) { RemoteText($0) }
    }

    #expect(try documentBytes(function) == documentBytes(romeThenOslo))
    #expect(try documentBytes(closure) == documentBytes(romeThenOslo))
  }

  @Test func noElementsWriteNothing() throws {
    let empty = RemoteVStack {
      RemoteForEach([String](), id: \.self) { name in RemoteText(name) }
    }

    #expect(try documentBytes(empty) == documentBytes(RemoteVStack {}))
  }

  /// SwiftUI's `ForEach` is no view of its own: a row spaces and weighs each repeated member.
  @Test func eachElementIsAMemberOfItsRow() throws {
    let repeated = RemoteHStack(spacing: Self.rowSpacing) {
      RemoteForEach(names, id: \.self) { name in
        RemoteText(name).flexWeight(1)
        RemoteSpacer()
      }
    }
    let byHand = RemoteHStack(spacing: Self.rowSpacing) {
      RemoteText("Rome").flexWeight(1)
      RemoteSpacer()
      RemoteText("Oslo").flexWeight(1)
      RemoteSpacer()
    }

    #expect(try documentBytes(repeated) == documentBytes(byHand))
  }

  @Test func aModifierGoesToEachElement() throws {
    // A padding of any length that is not 0.
    let padding: RemoteFloat = 5
    let repeated = RemoteHStack(spacing: Self.rowSpacing) {
      RemoteForEach(names, id: \.self) { name in RemoteText(name) }.padding(padding)
    }
    let byHand = RemoteHStack(spacing: Self.rowSpacing) {
      RemoteText("Rome").padding(padding)
      RemoteText("Oslo").padding(padding)
    }

    #expect(try documentBytes(repeated) == documentBytes(byHand))
  }
}

/// What a client writes without an `id` keeps compiling, and keeps its meaning, beside the
/// initializer that takes one.
@Suite struct RemoteForEachWithoutIDClientTests {
  private static func label(_ name: String) -> RemoteText { RemoteText(name) }

  @Test func trailingClosuresNeedNoID() throws {
    let fromArray = RemoteVStack { RemoteForEach(names) { RemoteText($0) } }
    let fromRange = RemoteVStack {
      RemoteForEach(0..<names.count) { index in RemoteText(names[index]) }
    }
    let fromSequence = RemoteVStack {
      RemoteForEach(names.enumerated()) { _, name in RemoteText(name) }
    }

    #expect(try documentBytes(fromArray) == documentBytes(romeThenOslo))
    #expect(try documentBytes(fromRange) == documentBytes(romeThenOslo))
    #expect(try documentBytes(fromSequence) == documentBytes(romeThenOslo))
  }

  @Test func aFunctionIsContent() throws {
    let repeated = RemoteVStack { RemoteForEach(names, content: Self.label) }

    #expect(try documentBytes(repeated) == documentBytes(romeThenOslo))
  }

  @Test func anInitializerReferenceStillTakesDataAndContent() throws {
    let makeLabels: ([String], (String) -> RemoteText) -> RemoteForEach<RemoteText> =
      RemoteForEach.init
    let makeLabelsByFullName: ([String], (String) -> RemoteText) -> RemoteForEach<RemoteText> =
      RemoteForEach.init(_:content:)
    let labels = RemoteVStack { makeLabels(names, Self.label) }
    let labelsByFullName = RemoteVStack { makeLabelsByFullName(names, Self.label) }

    #expect(try documentBytes(labels) == documentBytes(romeThenOslo))
    #expect(try documentBytes(labelsByFullName) == documentBytes(romeThenOslo))
  }
}

/// The bytes of a document showing `content`, for both `RemoteForEach` test files.
func documentBytes(_ content: some RemoteView) throws -> Data {
  try ConditionReaders.document(content).encodedData()
}
