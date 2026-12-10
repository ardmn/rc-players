import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame's passes (`NativeSwiftDocumentSession.resolveFrame` and `paintCommands`).
@Suite struct NativeSwiftFramePassTests {
  private typealias Spec = SizeAnimationPaintSpec

  /// A counter `c = c + 1` in a canvas that also reads a host float, as AndroidX steps it once
  /// per pass (androidx-logs/out-counter-rest.txt); we step it once per frame.
  private static let counterID = 380
  private static let hostFloatID = 350
  private static let hostFloatName = "hostFloat"
  private static let initialHostFloat: Float = 3
  private static let hostWrittenFloat: Float = 13
  private static let counterStep: Float = 1
  /// How many paints a host asks for between two frames.
  private static let paintsBetweenFrames = 3

  private static func counterSession() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        document.floatConstant(counterID, 0)
        document.floatConstant(hostFloatID, initialHostFloat)
        document.namedVariable(
          id: hostFloatID, type: NativeSwiftNamedVariableType.float, name: hostFloatName)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: Spec.widthID)
        canvas.floatExpression(
          counterID, [.variable(counterID), .literal(counterStep), FloatWord.add])
        canvas.drawRect(widthFrom: counterID)
        canvas.drawRect(widthFrom: hostFloatID)
      })
  }

  @Test func aCounterStepsOncePerFrameAcrossPaintsAfterAHostWrite() throws {
    let host = try Self.counterSession()
    let frameCounter = try #require(Spec.rectRightEdges(try host.commands())[1])
    #expect(host.session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))

    let paints = try (0..<Self.paintsBetweenFrames).map { _ in
      Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))
    }
    let nextFrame = Spec.rectRightEdges(try host.layOut(timeSeconds: 1))

    let framePaint = [Spec.shownWidth, frameCounter, Self.initialHostFloat]
    #expect(paints.allSatisfy { $0 == framePaint }, "\(paints)")
    #expect(
      nextFrame == [Spec.laidOutWidth, frameCounter + Self.counterStep, Self.hostWrittenFloat])
  }
}
