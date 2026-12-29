import Testing

@testable import RcCreation

extension RemoteCanvasSizeTests {
  /// What a test makes of a canvas's width, with the name the test is shown by.
  struct MadeOfWidth<Value>: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let value: @Sendable (RemoteFloat) -> Value

    init(_ name: String, _ value: @escaping @Sendable (RemoteFloat) -> Value) {
      (testDescription, self.value) = (name, value)
    }
  }

  /// The size is the first fault of an expression, wherever it stands.
  @Test(arguments: [
    MadeOfWidth("Int(width * 2) + 1") { RemoteFloat(RemoteInt(truncating: $0 * 2) + 1) },
    MadeOfWidth("infinity + width") { RemoteFloat(Float.infinity) + $0 },
  ])
  func anExpressionOfACanvasSizeIsRefusedOutsideItsCanvas(length: MadeOfWidth<RemoteFloat>) {
    let document = Self.documentKeepingWidth { width in
      RemoteColor.red.frame(width: length.value(width))
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
  }

  private static let count = RemoteVariable("count", default: 0)
  private static let level = RemoteVariable("level", default: 0.0)

  @Test(arguments: [
    MadeOfWidth<RemoteAction>("count = Int(infinity + width)") {
      .set(count, to: RemoteInt(truncating: RemoteFloat(Float.infinity) + $0))
    },
    MadeOfWidth<RemoteAction>("count = Int(infinity + width) + 1") {
      .set(count, to: RemoteInt(truncating: RemoteFloat(Float.infinity) + $0) + 1)
    },
    MadeOfWidth<RemoteAction>("level = Float(Int(infinity + width))") {
      .set(level, to: RemoteFloat(RemoteInt(truncating: RemoteFloat(Float.infinity) + $0)))
    },
  ])
  func anActionOfACanvasSizeIsRefused(action: MadeOfWidth<RemoteAction>) {
    let document = Self.documentKeepingWidth { width in
      RemoteButton(action: action.value(width)) { RemoteColor.red }
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
  }

  /// A canvas, then `content` made of its width.
  private static func documentKeepingWidth(
    _ content: (RemoteFloat) -> some RemoteView
  ) -> RemoteDocument {
    var keptWidth: RemoteFloat = 0
    let canvas = RemoteCanvas { _, size in keptWidth = size.width }

    return document {
      canvas
      content(keptWidth)
    }
  }
}
