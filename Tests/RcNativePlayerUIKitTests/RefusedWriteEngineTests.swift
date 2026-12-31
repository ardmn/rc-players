import Foundation
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A write of which the document can build no frame.
@Suite struct RefusedWriteEngineTests {
  private typealias SizedText = FailedFrameEffectsTests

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

    await engine.keepNamedWrite()

    #expect(await !engine.undoNamedWrite())
    let next = try await engine.frame(at: 1, wallClock: nil)
    #expect(next.snapshot.root.children.first?.text?.size == size)
  }
}
