import RcWireOperations
import Testing

@testable import RcCreation

extension RemoteCanvasSizeTests {
  /// Shapes that read the size in one place only.
  @Test(arguments: [
    MadeOfWidth<RemoteDrawShape>("the end of a line") {
      .line(from: RemotePoint(x: 0, y: 0), to: RemotePoint(x: $0, y: 0))
    },
    MadeOfWidth<RemoteDrawShape>("the start of a line") {
      .line(from: RemotePoint(x: $0, y: 0), to: RemotePoint(x: 0, y: 0))
    },
    MadeOfWidth<RemoteDrawShape>("the y of a point") {
      .line(from: RemotePoint(x: 0, y: 0), to: RemotePoint(x: 0, y: $0))
    },
    MadeOfWidth<RemoteDrawShape>("the centre of an arc") {
      .arc(center: RemotePoint(x: $0, y: 0), radius: 1, startAngle: 0, sweep: 1)
    },
    MadeOfWidth<RemoteDrawShape>("the radius of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: $0, startAngle: 0, sweep: 1)
    },
    MadeOfWidth<RemoteDrawShape>("the start of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: $0, sweep: 1)
    },
    MadeOfWidth<RemoteDrawShape>("the sweep of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: 0, sweep: $0)
    },
  ])
  func aSizeReadInOnePlaceOfAShapeIsWritten(shape: MadeOfWidth<RemoteDrawShape>) throws {
    let document = Self.document {
      RemoteCanvas { context, size in
        context.stroke(shape.value(size.width), with: .red, lineWidth: 1)
      }
    }

    let wire = try CanvasSizeWire(document)

    let drawing = try #require(wire.drawings.first)
    let width = try #require(wire.values.first { $0.type == ComponentValue.width })
    #expect(drawing.reads.contains(width.valueID))
  }
}
