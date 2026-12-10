import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// A host's string counts once against the frame's text however many places show it, and each
/// place costs bounded work; a document's string counts its bytes at every place.
@MainActor @Suite struct NativeHostStringBudgetTests {
  typealias Documents = NativeTestDocuments
  typealias Limits = RemoteComposeNativeExecutionLimits

  static let longest = Limits.longestDocumentTextBytes
  static let placementWork = Limits.hostStringPlacementWork

  /// The longest string a host can write today (`NativeSwiftDocumentDecoder.maximumStringBytes`).
  static let hostStringBytes = NativeSwiftDocumentDecoder.maximumStringBytes

  /// Places showing one host string whose bytes, counted at each, pass the default text budget.
  static let placesPastTheTextBudget = Limits().maximumTextBytes / hostStringBytes + 1

  /// Places a frame can show one host string within the default frame work.
  static let placesWithinTheFrameWork = 10

  /// Places showing one host string whose work, `hostStringPlacementWork` each, passes the
  /// default frame work.
  static let placesPastTheFrameWork = Limits().maximumFrameWork / placementWork + 1

  static func hostString(bytes: Int, filler: Character) -> String {
    String(repeating: filler, count: bytes)
  }

  @Test func aHostStringShownInManyPlacesCountsOnceInTheText() throws {
    let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    for _ in 0..<Self.placesPastTheTextBudget {
      try budget.recordStrings([hostString], limits: .init())
    }

    #expect(budget.textBytes == Self.hostStringBytes)
  }

  @Test func aNodesTextAndItsCopiesAreOnePlace() throws {
    let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    try budget.recordStrings([hostString, hostString, hostString], limits: .init())

    #expect(budget.work == Self.hostStringBytes)
  }

  @Test func distinctHostStringsAreChargedSeparately() throws {
    let bytes = 3_000
    let firstString = Self.hostString(bytes: bytes, filler: "a")
    let secondString = Self.hostString(bytes: bytes, filler: "b")
    let thirdString = Self.hostString(bytes: bytes / 2, filler: "c")
    var budget = NativeFrameBudget(hostStrings: [firstString, secondString, thirdString])

    try budget.recordStrings([firstString, secondString, thirdString], limits: .init())
    try budget.recordStrings([firstString, secondString, thirdString], limits: .init())

    #expect(budget.textBytes == bytes + bytes + bytes / 2)
  }

  @Test func aDocumentStringIsChargedAtEveryPlace() throws {
    let documentString = Self.hostString(bytes: 1_000, filler: "d")
    let places = 5
    var budget = NativeFrameBudget(hostStrings: [Self.hostString(bytes: 10, filler: "h")])

    for _ in 0..<places { try budget.recordStrings([documentString], limits: .init()) }

    #expect(budget.textBytes == places * documentString.utf8.count)
    #expect(budget.work == places * documentString.utf8.count)
  }

  /// A document can make text of `longestDocumentTextBytes`, so that length is still document text.
  @Test func aStringAsLongAsTheLongestDocumentTextIsChargedAtEveryPlace() throws {
    let longestDocumentText = Self.hostString(bytes: Self.longest, filler: "l")
    let anotherOfItsLength = Self.hostString(bytes: Self.longest, filler: "m")
    var budget = NativeFrameBudget()

    try budget.recordStrings([longestDocumentText], limits: .init())
    try budget.recordStrings([longestDocumentText], limits: .init())

    #expect(budget.textBytes == 2 * Self.longest)
    #expect(budget.chargesTheSame(longestDocumentText, as: anotherOfItsLength))
  }

  @Test func aStringLongerThanAnyDocumentTextCountsAsTheLongestDocumentText() throws {
    let longerThanADocument = Self.hostString(bytes: Self.longest + 1, filler: "l")
    var budget = NativeFrameBudget()

    try budget.recordStrings([longerThanADocument, longerThanADocument], limits: .init())

    #expect(budget.textBytes == Self.longest)
    #expect(budget.work == Self.placementWork)
  }

  @Test func aDocumentStringOfTheSameLengthSpendsTheSameText() {
    let budget = NativeFrameBudget()

    #expect(budget.chargesTheSame("40", as: "60"))
    #expect(!budget.chargesTheSame("40", as: "100"))
  }

  @Test func aHostStringSpendsTheSameTextOnlyAsItself() {
    let hostString = "60"
    let budget = NativeFrameBudget(hostStrings: [hostString])

    #expect(!budget.chargesTheSame("40", as: hostString))
    #expect(!budget.chargesTheSame(hostString, as: "40"))
    #expect(budget.chargesTheSame(hostString, as: hostString))
  }

  @Test func aStringLongerThanAnyDocumentTextSpendsTheSameTextOnlyAsItself() {
    let longerThanADocument = Self.hostString(bytes: Self.longest + 1, filler: "l")
    let anotherOfItsLength = Self.hostString(bytes: Self.longest + 1, filler: "m")
    let budget = NativeFrameBudget()

    #expect(!budget.chargesTheSame(longerThanADocument, as: anotherOfItsLength))
    #expect(budget.chargesTheSame(longerThanADocument, as: longerThanADocument))
  }

  @Test func theLongestDocumentTextIsAFullTextMergeInUTF8() {
    let textMergeUTF16Units = 16_384
    let utf8BytesPerUTF16Unit = 3

    #expect(Self.longest == textMergeUTF16Units * utf8BytesPerUTF16Unit)
  }

  @Test func hostStringsTogetherPastTheTextBudgetAreRefused() throws {
    let fitting = Limits().maximumTextBytes / Self.longest
    let fillers = Array("abcdefghijklmnop")
    let hostStrings = (0...fitting).map {
      Self.hostString(bytes: Self.longest, filler: fillers[$0])
    }
    var budget = NativeFrameBudget(hostStrings: hostStrings)

    for hostString in hostStrings.prefix(fitting) {
      try budget.recordStrings([hostString], limits: .init())
    }

    #expect(budget.textBytes == fitting * Self.longest)
    #expect(throws: RemoteComposeNativeLimitError.self) {
      try budget.recordStrings([hostStrings[fitting]], limits: .init())
    }
  }

  @Test func aHostStringInMorePlacesThanTheFrameWorkAllowsIsRefused() throws {
    let hostString = Self.hostString(bytes: Self.longest, filler: "m")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    #expect(throws: RemoteComposeNativeLimitError.self) {
      for _ in 0..<Self.placesPastTheFrameWork {
        try budget.recordStrings([hostString], limits: .init())
      }
    }
  }

  @Test func theSnapshotNamesTheHostsStringsOnlyWhileTheyStand() throws {
    let session = try NativeSwiftDocumentSession.open(data: Documents.label())
    let hostString = "from the host"

    let beforeTheWrite = try session.snapshot(timeSeconds: 0).hostStrings
    #expect(session.setString(hostString, for: Documents.labelName))
    let afterTheWrite = try session.snapshot(timeSeconds: 0).hostStrings
    #expect(session.clearNamedValue(Documents.labelName))
    let afterTheClear = try session.snapshot(timeSeconds: 0).hostStrings

    #expect(beforeTheWrite.isEmpty)
    #expect(afterTheWrite == [hostString])
    #expect(afterTheClear.isEmpty)
  }

  @Test func aCarriedHostStringIsStillTheHostsAfterTheSessionIsReopened() throws {
    let first = try NativeSwiftDocumentSession.open(data: Documents.label())
    let hostString = "from the host"
    #expect(first.setString(hostString, for: Documents.labelName))
    let second = try NativeSwiftDocumentSession.open(data: Documents.label())

    for (name, value) in first.writtenNamedValues() {
      #expect(second.restoreNamedValue(value, forDeclaredName: name))
    }

    #expect(try second.snapshot(timeSeconds: 0).hostStrings == [hostString])
  }

  @Test func aFrameShowingAHostStringInManyTextsRenders() throws {
    let document = Documents.hostStringTexts(count: Self.placesWithinTheFrameWork)
    let session = try NativeSwiftDocumentSession.open(data: document)
    let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")

    #expect(session.setString(hostString, for: Documents.hostStringName))

    #expect(throws: Never.self) { try Self.evaluateFrame(of: session) }
  }

  #if canImport(AppKit) && !canImport(UIKit)
    @Test func appKitUsesTheSelectedDocumentAndFrameLimits() throws {
      let document = Documents.hostStringTexts(count: 2, text: "abc")
      let smallDocument = try Limits(maximumDocumentBytes: document.count - 1)
      let smallText = try Limits(maximumTextBytes: 5)
      let fitsText = try Limits(maximumDocumentBytes: document.count, maximumTextBytes: 6)

      #expect(
        throws: RemoteComposeNativeLimitError.documentTooLarge(
          actual: document.count, maximum: document.count - 1)
      ) {
        _ = try NativeAppKitWindowController.makeView(
          data: document, executionLimits: smallDocument)
      }
      #expect(throws: RemoteComposeNativeLimitError.textTooLong(actual: 6, maximum: 5)) {
        _ = try NativeAppKitWindowController.makeView(data: document, executionLimits: smallText)
      }
      _ = try NativeAppKitWindowController.makeView(data: document, executionLimits: fitsText)
      _ = try NativeAppKitWindowController.makeView(data: document)
    }

    @Test func appKitDefaultsStillResolveAsFunctionReferences() throws {
      let document = Documents.label()
      let validate: (Data) throws -> Void = NativeMacPolicy.validateDocument
      let evaluate = NativeMacPolicy.evaluate
      let session = try NativeSwiftDocumentSession.open(data: document)
      let snapshot = try session.snapshot(timeSeconds: 0)

      try validate(document)
      let report = try evaluate(snapshot, .compatible)
      #expect(report.diagnostics.issues.isEmpty)
    }

    #if canImport(SwiftUI) && !targetEnvironment(macCatalyst)
      @Test func appKitSwiftUIHostDoesNotKeepViewUnderOldLimits() throws {
        let document = Documents.hostStringTexts(count: 2, text: "abc")
        let fits = try Limits(maximumTextBytes: 6)
        let tooSmall = try Limits(maximumTextBytes: 5)
        let adapter = RemoteComposeNativePlayerRepresentable(data: document, executionLimits: fits)
        let host = NativeMacRepresentableHost()

        host.load(
          data: adapter.data, policy: adapter.compatibilityPolicy,
          executionLimits: adapter.executionLimits)
        #expect(host.subviews.count == 1)

        host.load(data: Data(), policy: adapter.compatibilityPolicy, executionLimits: fits)
        #expect(host.subviews.count == 1)

        host.load(data: document, policy: adapter.compatibilityPolicy, executionLimits: tooSmall)
        #expect(host.subviews.isEmpty)
      }
    #endif
  #endif

  #if canImport(UIKit)
    @Test func uiKitUsesTheSelectedLimitsOnOpenAndLaterWrites() async throws {
      let document = Documents.hostStringTexts(count: 2, text: "abc")
      let tooSmall = try Limits(maximumTextBytes: 5)
      let fits = try Limits(maximumTextBytes: 7)
      var refused: [RemoteComposeNativePlayerError] = []
      let rejected = RemoteComposeNativePlayerViewController(
        data: document, executionLimits: tooSmall, resourceResolver: nil,
        onError: { refused.append($0) })
      let accepted = RemoteComposeNativePlayerView(
        data: document, executionLimits: fits, resourceResolver: nil)
      try await waitUntil("the players finish opening") {
        !rejected.isOpeningDocument && !accepted.isOpeningDocument
      }
      try #require(refused.count == 1)
      if case .decode(let message) = refused[0] {
        #expect(message == "Native frame text is 6 UTF-8 bytes; the limit is 5")
      } else {
        Issue.record("Expected the frame text limit to reject the initial document")
      }
      #expect(await accepted.setString("abcdefg", for: Documents.hostStringName))
      #expect(await accepted.setString("abcdefgh", for: Documents.hostStringName) == false)
    }

    @Test func theUIKitFrameCountsAHostStringOnceInTheTextBudget() throws {
      let document = Documents.hostStringTexts(count: Self.placesWithinTheFrameWork)
      let session = try NativeSwiftDocumentSession.open(data: document)
      let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")
      let twoHostStringsOfText = try RemoteComposeNativeExecutionLimits(
        maximumTextBytes: 2 * Self.hostStringBytes)

      #expect(session.setString(hostString, for: Documents.hostStringName))

      #expect(throws: Never.self) {
        try Self.evaluateFrame(of: session, limits: twoHostStringsOfText)
      }
    }
  #endif

  static func evaluateFrame(
    of session: NativeSwiftDocumentSession, limits: Limits = .init()
  ) throws {
    let snapshot = try session.snapshot(timeSeconds: 0)
    #if canImport(AppKit) && !canImport(UIKit)
      _ = try NativeMacPolicy.evaluate(
        snapshot, compatibility: .compatible, executionLimits: limits)
    #elseif canImport(UIKit)
      _ = try NativeDocument(
        frame: NativeSnapshotSessionHandle.Frame(
          session: session, snapshot: snapshot, wallClock: nil),
        timeSeconds: 0, limits: limits)
    #endif
  }
}
