import Foundation
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A write of which the document can build no frame.
@Suite struct RefusedWriteEngineTests {
  private typealias SizedText = FailedFrameEffectsTests

  @Test func theNextFrameIsBuiltFromTheStateBeforeTheWrite() async throws {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: SizedText.document(playing: .haptic),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let refused = RemoteComposeNativeNamedValue.float(SizedText.refusedSize)
    await #expect(throws: NativeSwiftCoreError.self) {
      try await engine.apply(.setNamed(SizedText.sizeName, value: refused))
    }

    let next = try await engine.frame(at: 1, wallClock: nil)

    #expect(String(describing: next.snapshot.root) == String(describing: opened.snapshot.root))
    #expect(await engine.writtenNamedValues().isEmpty)
  }
}
