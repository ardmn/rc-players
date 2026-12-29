import RcWireOperations
import Testing

@testable import RcCreation

extension RemoteCanvasSizeTests {
  /// Shapes that read the size in one place only.
  @Test(
    arguments: [
      { @Sendable width in .line(from: RemotePoint(x: 0, y: 0), to: RemotePoint(x: width, y: 0)) },
      { @Sendable width in
        .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: width, sweep: 1)
      },
      { @Sendable width in
        .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: 0, sweep: width)
      },
    ] as [@Sendable (RemoteFloat) -> RemoteDrawShape])
  func aSizeReadInOnePlaceOfAShapeIsWritten(
    shape: @Sendable (RemoteFloat) -> RemoteDrawShape
  ) throws {
    let document = Self.document {
      RemoteCanvas { context, size in
        context.stroke(shape(size.width), with: .red, lineWidth: 1)
      }
    }

    let wire = try CanvasSizeWire(document)

    let drawing = try #require(wire.drawings.first)
    let width = try #require(wire.values.first { $0.type == ComponentValue.width })
    #expect(drawing.reads.contains(width.valueID))
  }
}
