import RcWireOperations
import Testing

@testable import RcCreation

extension RemoteCanvasSizeTests {
  /// A shape made of a canvas's width, with the name the test is shown by.
  struct ShapeOfWidth: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let make: @Sendable (RemoteFloat) -> RemoteDrawShape

    init(_ testDescription: String, _ make: @escaping @Sendable (RemoteFloat) -> RemoteDrawShape) {
      (self.testDescription, self.make) = (testDescription, make)
    }
  }

  /// Shapes that read the size in one place only.
  @Test(arguments: [
    ShapeOfWidth("the end of a line") {
      .line(from: RemotePoint(x: 0, y: 0), to: RemotePoint(x: $0, y: 0))
    },
    ShapeOfWidth("the start of a line") {
      .line(from: RemotePoint(x: $0, y: 0), to: RemotePoint(x: 0, y: 0))
    },
    ShapeOfWidth("the y of a point") {
      .line(from: RemotePoint(x: 0, y: 0), to: RemotePoint(x: 0, y: $0))
    },
    ShapeOfWidth("the centre of an arc") {
      .arc(center: RemotePoint(x: $0, y: 0), radius: 1, startAngle: 0, sweep: 1)
    },
    ShapeOfWidth("the radius of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: $0, startAngle: 0, sweep: 1)
    },
    ShapeOfWidth("the start of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: $0, sweep: 1)
    },
    ShapeOfWidth("the sweep of an arc") {
      .arc(center: RemotePoint(x: 0, y: 0), radius: 1, startAngle: 0, sweep: $0)
    },
  ])
  func aSizeReadInOnePlaceOfAShapeIsWritten(shape: ShapeOfWidth) throws {
    let document = Self.document {
      RemoteCanvas { context, size in
        context.stroke(shape.make(size.width), with: .red, lineWidth: 1)
      }
    }

    let wire = try CanvasSizeWire(document)

    let drawing = try #require(wire.drawings.first)
    let width = try #require(wire.values.first { $0.type == ComponentValue.width })
    #expect(drawing.reads.contains(width.valueID))
  }

  /// A path's points are written once for every canvas, so none can be the canvas's size.
  @Test func aPathAloneDeclaresNoSize() throws {
    let path = try #require(RemotePath(svg: "M4 12 L9 17 L20 6"))
    let document = Self.document {
      RemoteCanvas { context, _ in context.stroke(.path(path), with: .red, lineWidth: 1) }
    }

    #expect(try CanvasSizeWire(document).values.isEmpty)
  }
}
