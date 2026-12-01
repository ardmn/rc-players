import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// A host's string renders at any length, as AndroidX lays it out
/// (`AndroidRemoteContext.setNamedStringOverride`): it counts once against the frame's text, and
/// each text showing it costs bounded work; a document's text counts its bytes each time.
@MainActor @Suite(.serialized) struct NativeHostStringBudgetTests {
  typealias Documents = NativeHostValueDocuments
  typealias Limits = RemoteComposeNativeExecutionLimits

  static let longest = Limits.longestDocumentTextBytes
  static let placementWork = Limits.hostStringPlacementWork

  /// A display's refresh rate, and a quarter of its frame: the most the text budget may take.
  static let displayFramesPerSecond = 60
  @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
  static var textBudgetTimePerFrame: Duration { .seconds(1) / displayFramesPerSecond / 4 }

  /// The places a host string shown by more of them than this exceeds the default frame work.
  static let placesPastTheFrameWork = Limits.default.maximumFrameWork / placementWork + 1

  /// A host string longer than any document text (`longestDocumentTextBytes`), and one shorter,
  /// which only the snapshot's host strings tell apart from a document's.
  static let hostStrings = [
    String(repeating: "x", count: 100_000), String(repeating: "y", count: 40_000),
  ]

  /// Up to four texts: from two up, the 100 KB string counted once per text would be over the
  /// frame's 192 KiB of text.
  @Test(arguments: 1...4)
  func aHostStringShownByManyTextsRenders(_ textCount: Int) async throws {
    for hostString in Self.hostStrings {
      let label = "\(textCount) texts of \(hostString.utf8.count) bytes"
      let document = Documents.hostStringTexts(count: textCount)

      try await Self.expectRenders(document, showing: hostString, label: label)
    }
  }

  @Test func theSnapshotNamesTheHostsStringsOnlyWhileTheyStand() throws {
    let session = try NativeSwiftDocumentSession.open(data: Documents.hostStringTexts(count: 1))
    let hostString = "from the host"

    let beforeTheWrite = try session.snapshot(timeSeconds: 0).hostStrings
    #expect(session.setString(hostString, for: Documents.hostStringName))
    let afterTheWrite = try session.snapshot(timeSeconds: 0).hostStrings
    #expect(session.clearNamedValue(Documents.hostStringName))
    let afterTheClear = try session.snapshot(timeSeconds: 0).hostStrings

    #expect(beforeTheWrite.isEmpty)
    #expect(afterTheWrite == [hostString])
    #expect(afterTheClear.isEmpty)
  }

  /// A node's text and its accessibility copy are one place: the host string counts once in the
  /// text, and each place costs `hostStringPlacementWork`.
  @Test func aHostStringCountsOnceInTheTextAndItsWorkOncePerPlace() throws {
    let hostBytes = 40_000
    let hostString = String(repeating: "h", count: hostBytes)
    var budget = NativeFrameBudget(hostStrings: [hostString])

    let places = 2
    for _ in 0..<places { try budget.recordStrings([hostString, hostString], limits: .default) }

    #expect(budget.textBytes == hostBytes)
    #expect(budget.work == places * Self.placementWork)
  }

  @Test func aShortHostStringCostsItsOwnLengthOfWork() throws {
    let hostString = "short"
    var budget = NativeFrameBudget(hostStrings: [hostString])

    try budget.recordStrings([hostString], limits: .default)

    #expect(budget.work == hostString.utf8.count)
  }

  /// A string longer than any document can make is a host's whatever the snapshot names, and
  /// counts at most the longest document text.
  @Test func aStringLongerThanAnyDocumentTextCountsAsTheLongestDocumentText() throws {
    var budget = NativeFrameBudget()

    try budget.recordStrings([NativeHostStrings.overTheTextBudget], limits: .default)

    #expect(budget.textBytes == Self.longest)
    #expect(budget.work == Self.placementWork)
  }

  /// A `TextMerge` result holds at most 16K UTF-16 units (TextMerge.java:41), each at most 3
  /// UTF-8 bytes.
  @Test func theLongestDocumentTextIsAFullTextMergeInUTF8() {
    let textMergeUTF16Units = 16 * 1024
    let utf8BytesPerUTF16Unit = 3

    #expect(Self.longest == textMergeUTF16Units * utf8BytesPerUTF16Unit)
  }

  /// A document's string counts its bytes each time it is shown, so repeating one runs out of the
  /// frame's text.
  @Test func aDocumentStringCountsItsBytesEachTimeItIsShown() throws {
    let documentText = String(repeating: "d", count: 40_000)
    let placesPastTheText = Limits.default.maximumTextBytes / documentText.utf8.count + 1
    var budget = NativeFrameBudget(hostStrings: ["a host's"])

    #expect(throws: RemoteComposeNativeLimitError.self) {
      for _ in 0..<placesPastTheText {
        try budget.recordStrings([documentText], limits: .default)
      }
    }
  }

  /// A megabyte host string shown in more places than the frame's work allows is refused rather
  /// than laid out once per place: 60 texts would be 60 MB of layout on the main thread.
  @Test func aMegabyteHostStringInManyPlacesExceedsTheFrameWork() throws {
    let hostString = NativeHostStrings.megabyte(of: "m")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    #expect(throws: RemoteComposeNativeLimitError.self) {
      for _ in 0..<Self.placesPastTheFrameWork {
        try budget.recordStrings([hostString], limits: .default)
      }
    }
  }

  /// Finding a host string at a place reads its storage, not its contents: a frame showing a
  /// non-ASCII megabyte at every place the work allows stays far under one 60 Hz frame (hashing it
  /// at each place, as the budget once did, took 4.5 to 10 s).
  @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
  @Test func findingAHostStringAtAPlaceDoesNotReadItsContents() throws {
    let hostString = NativeHostStrings.megabyte(of: "\u{E9}")
    let mostPlaces = Self.placesPastTheFrameWork - 1
    var budget = NativeFrameBudget(hostStrings: [hostString])

    let elapsed = try ContinuousClock().measure {
      for _ in 0..<mostPlaces { try budget.recordStrings([hostString], limits: .default) }
    }

    #expect(budget.textBytes == Self.longest)
    #expect(elapsed < Self.textBudgetTimePerFrame, "\(elapsed)")
  }

  /// A frame lists the host's strings without reading them (hashing a non-ASCII megabyte into a
  /// set, as the snapshot once did, took about 10 ms a frame).
  @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
  @Test func aFrameListsTheHostsStringsWithoutReadingThem() throws {
    let session = try NativeSwiftDocumentSession.open(data: Documents.hostStringTexts(count: 1))
    let hostString = NativeHostStrings.megabyte(of: "\u{E9}")
    let frames = 10
    #expect(session.setString(hostString, for: Documents.hostStringName))

    let elapsed = try ContinuousClock().measure {
      for frame in 0..<frames {
        // A new measured size each frame, as a relayout reports, so no frame is a cached one.
        let measured = NativeSwiftMeasuredSize(width: Float(frame), height: 1)
        _ = try session.snapshot(
          timeSeconds: 0, measuredComponents: [Documents.firstTextComponentID: measured])
      }
    }

    #expect(elapsed < Self.textBudgetTimePerFrame * frames, "\(elapsed)")
  }

  #if canImport(AppKit) && !canImport(UIKit)
    @Test func manyTextsShowingAMegabyteHostStringFailTheAppKitFrame() throws {
      let document = Documents.hostStringTexts(count: Self.placesPastTheFrameWork)
      let session = try NativeSwiftDocumentSession.open(data: document)

      #expect(session.setString(NativeHostStrings.megabyte(of: "m"), for: Documents.hostStringName))

      #expect(throws: RemoteComposeNativeLimitError.self) { try Self.evaluateFrame(of: session) }
    }
  #endif

  /// A canvas's text draws cost what text nodes do: a megabyte host string drawn in as many places
  /// is refused the same way, not laid out once per draw.
  @Test func manyCanvasDrawsOfAMegabyteHostStringExceedTheFrameWork() throws {
    let document = Documents.hostStringCanvasDraws(count: Self.placesPastTheFrameWork)
    let session = try NativeSwiftDocumentSession.open(data: document)

    #expect(session.setString(NativeHostStrings.megabyte(of: "m"), for: Documents.hostStringName))

    #expect(throws: RemoteComposeNativeLimitError.self) { try Self.evaluateFrame(of: session) }
  }

  /// A chart's 20-byte label, drawn more times than the frame's work holds at one command plus
  /// the label's bytes per draw: AndroidX and the Kotlin player draw it every time.
  static let chartLabel = String(repeating: "l", count: 20)
  static let drawsPastAPerDrawCharge =
    Limits.default.maximumFrameWork / (1 + chartLabel.utf8.count) + 1

  @Test func aCanvasDrawingADocumentLabelThousandsOfTimesRenders() throws {
    let document = Documents.documentLabelCanvasDraws(
      Self.chartLabel, count: Self.drawsPastAPerDrawCharge)
    let session = try NativeSwiftDocumentSession.open(data: document)

    #expect(throws: Never.self) { try Self.evaluateFrame(of: session) }
  }

  @Test func aDocumentStringACanvasDrawsCountsItsBytesOncePerFrame() throws {
    let draws = 3
    var budget = NativeFrameBudget()

    for _ in 0..<draws { try budget.recordCanvasText(Self.chartLabel, limits: .default) }

    #expect(budget.textBytes == Self.chartLabel.utf8.count)
    #expect(budget.work == Self.chartLabel.utf8.count)
  }

  /// The corpus's headphone card shows its title and detail in several places; a megabyte in
  /// either or both renders, as on Kotlin.
  @Test(arguments: [["USER:title"], ["USER:detail"], ["USER:title", "USER:detail"]])
  func theHeadphoneCardRendersAMegabyteTitleAndDetail(_ hostNames: [String]) throws {
    let card = Self.repositoryRoot.appendingPathComponent(
      "rc-player/edit/src/jvmTest/fixtures/cadence-headphone-fixed.rc")
    let session = try NativeSwiftDocumentSession.open(data: try Data(contentsOf: card))
    let fillers: [String: String] = ["USER:title": "t", "USER:detail": "d"]

    for name in hostNames {
      let filler = try #require(fillers[name])
      #expect(session.setString(NativeHostStrings.megabyte(of: filler), for: name), "\(name)")
    }

    #if canImport(AppKit) && !canImport(UIKit)
      #expect(throws: Never.self, "\(hostNames)") { try Self.evaluateFrame(of: session) }
    #endif
  }

  /// The corpus's banner shows three host strings; at a megabyte each it renders, as on Kotlin.
  @Test func theBannerRendersThreeMegabyteHostStrings() throws {
    let banner = Self.repositoryRoot.appendingPathComponent(
      "renders/ts-empty-font-height/banner.rc")
    let session = try NativeSwiftDocumentSession.open(data: try Data(contentsOf: banner))
    let hostStrings: [String: String] = [
      "USER:headline": NativeHostStrings.megabyte(of: "a"),
      "USER:body": NativeHostStrings.megabyte(of: "b"),
      "USER:cta": NativeHostStrings.megabyte(of: "c"),
    ]

    for (name, hostString) in hostStrings {
      #expect(session.setString(hostString, for: name), "\(name)")
    }

    let snapshot = try session.snapshot(timeSeconds: 0)
    #expect(Set(snapshot.hostStrings) == Set(hostStrings.values))
    #if canImport(AppKit) && !canImport(UIKit)
      #expect(throws: Never.self) { try Self.evaluateFrame(of: session) }
    #endif
    var budget = NativeFrameBudget(hostStrings: snapshot.hostStrings)
    #expect(throws: Never.self) {
      for hostString in hostStrings.values {
        try budget.recordStrings([hostString], limits: .default)
      }
    }
  }

  // MARK: - Helpers

  static var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  /// Builds the session's frame at time 0 as this platform's player does, with the default
  /// limits, throwing what the frame's budget refuses.
  static func evaluateFrame(of session: NativeSwiftDocumentSession) throws {
    let snapshot = try session.snapshot(timeSeconds: 0)
    #if canImport(AppKit) && !canImport(UIKit)
      _ = try NativeMacPolicy.evaluate(snapshot, compatibility: .compatible)
    #elseif canImport(UIKit)
      _ = try NativeDocument(
        frame: NativeSnapshotSessionHandle.Frame(
          session: session, snapshot: snapshot, wallClock: nil),
        timeSeconds: 0, limits: .default)
    #endif
  }

  /// Opens `document`, writes `hostString` to ``NativeHostValueDocuments/hostStringName``, and
  /// expects the frame to render: through the AppKit policy, or in a UIKit player view.
  static func expectRenders(_ document: Data, showing hostString: String, label: String)
    async throws
  {
    #if canImport(AppKit) && !canImport(UIKit)
      let session = try NativeSwiftDocumentSession.open(data: document)
      #expect(session.setString(hostString, for: Documents.hostStringName), "\(label)")
      #expect(throws: Never.self, "\(label)") { try evaluateFrame(of: session) }
    #elseif canImport(UIKit)
      var errors: [RemoteComposeNativePlayerError] = []
      let view = RemoteComposeNativePlayerView(
        data: document, resourceResolver: nil, onError: { errors.append($0) })
      let side = CGFloat(Documents.documentSide)
      view.frame = CGRect(x: 0, y: 0, width: side, height: side)
      try await waitUntil("\(label) opens", within: 60) {
        !view.isOpeningDocument && !view.isBusy
      }
      let result = await view.submit(.text(hostString), for: Documents.hostStringName)
      #expect(result == .accepted, "\(label)")
      try await waitUntil("\(label) settles", within: 60) { !view.isBusy }
      view.setNeedsLayout()
      view.layoutIfNeeded()
      #expect(errors.isEmpty, "\(label): \(errors)")
    #endif
  }
}
