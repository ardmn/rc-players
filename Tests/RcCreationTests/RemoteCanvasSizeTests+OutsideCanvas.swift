import Testing

@testable import RcCreation

extension RemoteCanvasSizeTests {
  /// The size is the first fault of an expression, wherever it stands.
  @Test(
    arguments: [
      { @Sendable width in RemoteFloat(RemoteInt(truncating: width * 2) + 1) },
      { @Sendable width in RemoteFloat(Float.infinity) + width },
    ] as [@Sendable (RemoteFloat) -> RemoteFloat])
  func anExpressionOfACanvasSizeIsRefusedOutsideItsCanvas(
    length: @Sendable (RemoteFloat) -> RemoteFloat
  ) {
    var keptWidth: RemoteFloat = 0
    let canvas = RemoteCanvas { _, size in keptWidth = size.width }
    let document = Self.document {
      canvas
      RemoteColor.red.frame(width: length(keptWidth))
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
  }

  @Test func anActionOfACanvasSizeIsRefused() {
    let (count, level) = (
      RemoteVariable("count", default: 0), RemoteVariable("level", default: 0.0)
    )
    var keptWidth: RemoteFloat = 0
    let canvas = RemoteCanvas { _, size in keptWidth = size.width }
    let actions: [(RemoteFloat) -> RemoteAction] = [
      { width in .set(count, to: RemoteInt(truncating: RemoteFloat(Float.infinity) + width)) },
      { width in
        .set(count, to: RemoteInt(truncating: RemoteFloat(Float.infinity) + width) + 1)
      },
      { width in
        .set(level, to: RemoteFloat(RemoteInt(truncating: RemoteFloat(Float.infinity) + width)))
      },
    ]

    for action in actions {
      let document = Self.document {
        canvas
        RemoteButton(action: action(keptWidth)) { RemoteColor.red }
      }

      #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
    }
  }
}
