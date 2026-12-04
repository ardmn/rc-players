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
      try budget.recordStrings([hostString], strategy: .init())
    }

    #expect(budget.textBytes == Self.hostStringBytes)
  }

  @Test func aNodesTextAndItsCopiesAreOnePlace() throws {
    let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    try budget.recordStrings([hostString, hostString, hostString], strategy: .init())

    #expect(budget.work == Self.hostStringBytes)
  }

  @Test func distinctHostStringsAreChargedSeparately() throws {
    let bytes = 3_000
    let firstString = Self.hostString(bytes: bytes, filler: "a")
    let secondString = Self.hostString(bytes: bytes, filler: "b")
    let thirdString = Self.hostString(bytes: bytes / 2, filler: "c")
    var budget = NativeFrameBudget(hostStrings: [firstString, secondString, thirdString])

    try budget.recordStrings([firstString, secondString, thirdString], strategy: .init())
    try budget.recordStrings([firstString, secondString, thirdString], strategy: .init())

    #expect(budget.textBytes == bytes + bytes + bytes / 2)
  }

  @Test func aDocumentStringIsChargedAtEveryPlace() throws {
    let documentString = Self.hostString(bytes: 1_000, filler: "d")
    let places = 5
    var budget = NativeFrameBudget(hostStrings: [Self.hostString(bytes: 10, filler: "h")])

    for _ in 0..<places { try budget.recordStrings([documentString], strategy: .init()) }

    #expect(budget.textBytes == places * documentString.utf8.count)
    #expect(budget.work == places * documentString.utf8.count)
  }

  @Test func aStringLongerThanAnyDocumentTextCountsAsTheLongestDocumentText() throws {
    let longerThanADocument = Self.hostString(bytes: Self.longest + 1, filler: "l")
    var budget = NativeFrameBudget()

    try budget.recordStrings([longerThanADocument, longerThanADocument], strategy: .init())

    #expect(budget.textBytes == Self.longest)
    #expect(budget.work == Self.placementWork)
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
      try budget.recordStrings([hostString], strategy: .init())
    }

    #expect(budget.textBytes == fitting * Self.longest)
    #expect(throws: RemoteComposeNativeLimitError.self) {
      try budget.recordStrings([hostStrings[fitting]], strategy: .init())
    }
  }

  @Test func aHostStringInMorePlacesThanTheFrameWorkAllowsIsRefused() throws {
    let hostString = Self.hostString(bytes: Self.longest, filler: "m")
    var budget = NativeFrameBudget(hostStrings: [hostString])

    #expect(throws: RemoteComposeNativeLimitError.self) {
      for _ in 0..<Self.placesPastTheFrameWork {
        try budget.recordStrings([hostString], strategy: .init())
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
    @Test func appKitMakeViewUsesTheHostsExecutionStrategy() throws {
      let text = Self.hostString(bytes: 3_950, filler: "a")
      let document = Documents.hostStringTexts(count: 50, text: text)
      let allowOnlyText = RemoteComposeNativeExecutionStrategy { excess in
        if case .textBytes = excess { return true }
        return false
      }

      #expect(throws: RemoteComposeNativeLimitError.textTooLong(actual: 197_500, maximum: 196_608))
      {
        _ = try NativeAppKitWindowController.makeView(data: document)
      }
      _ = try NativeAppKitWindowController.makeView(data: document, executionStrategy: .trusted())
      _ = try NativeAppKitWindowController.makeView(
        data: document, executionStrategy: allowOnlyText)
    }

    @Test func appKitTrustedStillRefusesMalformedDocuments() {
      #expect(throws: NativeSwiftCoreError.self) {
        _ = try NativeAppKitWindowController.makeView(data: Data(), executionStrategy: .trusted())
      }
    }

    @Test func appKitUsesTheSelectedStrategyForBothDocumentAndFrameLimits() throws {
      let document = Documents.hostStringTexts(count: 2, text: "abc")
      let smallDocumentBudget = RemoteComposeNativeExecutionStrategy.trusted(
        limits: .init(maximumDocumentBytes: document.count - 1))
      let smallTextBudget = RemoteComposeNativeExecutionStrategy(limits: .init(maximumTextBytes: 5))

      #expect(throws: RemoteComposeNativeLimitError.documentTooLarge(
        actual: document.count, maximum: document.count - 1))
      {
        _ = try NativeAppKitWindowController.makeView(data: document, executionStrategy: smallDocumentBudget)
      }
      #expect(throws: RemoteComposeNativeLimitError.textTooLong(actual: 6, maximum: 5)) {
        _ = try NativeAppKitWindowController.makeView(data: document, executionStrategy: smallTextBudget)
      }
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
  #endif

  #if canImport(UIKit)
    @Test func uiKitControllerUsesTheHostsExecutionStrategyOnOpen() async throws {
      let document = Documents.hostStringTexts(count: 2, text: "abc")
      let textLimit = Limits(maximumTextBytes: 5)
      var refused: [RemoteComposeNativePlayerError] = []
      let useDefault = RemoteComposeNativePlayerViewController(
        data: document, executionLimits: textLimit, resourceResolver: nil,
        onError: { refused.append($0) })
      let trusted = RemoteComposeNativePlayerViewController(
        data: document, executionStrategy: .trusted(limits: textLimit),
        resourceResolver: nil)

      try await waitUntil("the players finish opening") {
        !useDefault.isOpeningDocument && !trusted.isOpeningDocument
      }
      try #require(refused.count == 1)
      #expect(
        Self.decodeMessage(refused[0]) == "Native frame text is 6 UTF-8 bytes; the limit is 5")
      #expect(await trusted.playerView.setString("ok", for: Documents.hostStringName))
    }

    @Test func uiKitViewUsesTheHostsExecutionStrategyOnWriteAndLaterFrames() async throws {
      let document = Documents.hostStringTexts(count: 2, text: "ab")
      let textLimit = Limits(maximumTextBytes: 5)
      var refused: [RemoteComposeNativePlayerError] = []
      var trustedErrors: [RemoteComposeNativePlayerError] = []
      var trustedDiagnostics = 0
      let useDefault = RemoteComposeNativePlayerView(
        data: document, executionLimits: textLimit, resourceResolver: nil,
        onError: { refused.append($0) })
      let trusted = RemoteComposeNativePlayerView(
        data: document, executionStrategy: .trusted(limits: textLimit),
        resourceResolver: nil,
        onDiagnostics: { _ in trustedDiagnostics += 1 },
        onError: { trustedErrors.append($0) })
      try await waitUntil("the players finish opening") {
        !useDefault.isOpeningDocument && !trusted.isOpeningDocument
      }
      try #require(await useDefault.setString("ok", for: Documents.hostStringName))
      try #require(refused.isEmpty)

      #expect(await useDefault.setString("abcdef", for: Documents.hostStringName) == false)
      try #require(refused.count == 1)
      #expect(
        Self.decodeMessage(refused[0]) == "Native frame text is 6 UTF-8 bytes; the limit is 5")
      #expect(await trusted.setString("abcdef", for: Documents.hostStringName))
      try await waitUntil("the trusted write settles") { !trusted.isBusy }
      let beforeTheFrame = trustedDiagnostics
      trusted.renderFrame(at: 1)
      try await waitUntil("the subsequent frame settles") { !trusted.isBusy }
      #expect(trustedDiagnostics > beforeTheFrame)
      #expect(trustedErrors.isEmpty)
    }

    private static func decodeMessage(_ error: RemoteComposeNativePlayerError) -> String? {
      guard case .decode(let message) = error else { return nil }
      return message
    }

    @Test func uiKitChangingLimitsPreservesTheCustomOverageRule() async throws {
      let document = Documents.hostStringTexts(count: 2, text: "ab")
      let strategy = RemoteComposeNativeExecutionStrategy(limits: .init(maximumTextBytes: 5)) {
        $0 == .textBytes(actual: 6, maximum: 4)
      }
      let view = RemoteComposeNativePlayerView(
        data: document, executionStrategy: strategy, resourceResolver: nil)
      try await waitUntil("the document opens") { !view.isOpeningDocument }

      view.configureExecutionLimits(.init(maximumTextBytes: 4))
      try await waitUntil("the document reopens under the replacement strategy") { !view.isOpeningDocument }

      #expect(await view.setString("abcdef", for: Documents.hostStringName))
      #expect(await view.setString("abcdefg", for: Documents.hostStringName) == false)
    }

    @Test func theUIKitFrameCountsAHostStringOnceInTheTextBudget() throws {
      let document = Documents.hostStringTexts(count: Self.placesWithinTheFrameWork)
      let session = try NativeSwiftDocumentSession.open(data: document)
      let hostString = Self.hostString(bytes: Self.hostStringBytes, filler: "h")
      let twoHostStringsOfText = RemoteComposeNativeExecutionLimits(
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
      _ = try NativeMacPolicy.evaluate(snapshot, compatibility: .compatible)
    #elseif canImport(UIKit)
      _ = try NativeDocument(
        frame: NativeSnapshotSessionHandle.Frame(
          session: session, snapshot: snapshot, wallClock: nil),
        timeSeconds: 0, executionStrategy: .init(limits: limits))
    #endif
  }
}
