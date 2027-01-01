import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A write of which the document can build no frame.
@Suite struct RefusedWriteEngineTests {
  private typealias SizedText = FailedFrameEffectsTests
  private static let maximumName = "scrollMaximum"

  /// Of a document whose frames keep a copy of the session, taken when the session next changes.
  private static func engineOfAScrolledRow() async throws -> NativePlayerEngine {
    try await NativePlayerEngine.open(
      data: NativeTestDocuments.scrolledRow(maximumName: maximumName),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes
    ).0
  }

  @Test func theNextFrameIsBuiltFromTheStateBeforeTheWrite() async throws {
    let (engine, _) = try await NativePlayerEngine.open(
      data: SizedText.document(playing: .haptic),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let refused = RemoteComposeNativeNamedValue.float(SizedText.refusedSize)
    await #expect(throws: NativeSwiftCoreError.self) {
      try await engine.apply(.setNamed(SizedText.sizeName, value: refused))
    }

    let next = try await engine.frame(at: 1, wallClock: nil)

    let text = try #require(next.snapshot.root.children.first?.text)
    #expect(text.size == SizedText.shownSize)
    #expect(await engine.writtenNamedValues().isEmpty)
  }

  @Test func aWriteThatIsKeptCannotBeTakenBack() async throws {
    let (engine, _) = try await NativePlayerEngine.open(
      data: SizedText.document(playing: .haptic),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let size = SizedText.shownSize + 1
    _ = try await engine.apply(.setNamed(SizedText.sizeName, value: .float(size)))

    engine.keepNamedWrite()

    #expect(await !engine.undoNamedWrite())
    let next = try await engine.frame(at: 1, wallClock: nil)
    #expect(next.snapshot.root.children.first?.text?.size == size)
  }

  /// The frame of a refused write is never shown, so only the frame before it needs a copy.
  @Test func aRefusedWriteThatIsTakenBackCopiesTheSessionOnce() async throws {
    let engine = try await Self.engineOfAScrolledRow()
    let copiesBefore = engine.workCount.copies
    _ = try await engine.apply(.setNamed(Self.maximumName, value: .float(1)))

    #expect(await engine.undoNamedWrite())

    #expect(engine.workCount.copies == copiesBefore + 1)
  }

  /// An undo that finds nothing to take back leaves the frame on screen its copy: a resize still
  /// lays that frame out with its own values.
  @Test func anUndoOfAWriteThatIsKeptLeavesTheFrameItsCopy() async throws {
    let engine = try await Self.engineOfAScrolledRow()
    let write = try await engine.apply(.setNamed(Self.maximumName, value: .float(1)))
    let shown = try #require(write.frame)
    engine.keepNamedWrite()

    #expect(await !engine.undoNamedWrite())
    _ = try await engine.apply(.setNamed(Self.maximumName, value: .float(2)))

    let laidOutAgain = try #require(shown.sessionCopy).refinedSnapshot(
      timeSeconds: 0, wallClock: nil, measuredComponents: [:])
    #expect(firstScroll(in: shown.snapshot.root)?.scrollMaximum == 1)
    #expect(firstScroll(in: laidOutAgain.root)?.scrollMaximum == 1)
  }
}
