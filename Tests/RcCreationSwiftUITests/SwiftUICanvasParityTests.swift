import Foundation
import RcCreationSwiftUI
import RcNativePlayerCore
import RcWireOperations
import Testing

private func rectangularPath(x: Double, y: Double, width: Double, height: Double) -> RemotePath {
  RemotePath { path in
    path.move(to: x, y)
    path.addLine(to: x + width, y)
    path.addLine(to: x + width, y + height)
    path.addLine(to: x, y + height)
    path.closeSubpath()
  }
}

@Suite struct SwiftUICanvasWireTests {
  @Test func circleAndEllipseFactoriesPreserveTheWireOperations() throws {
    let paint = RemoteColor(red: 1, green: 0, blue: 0)
    func fill(_ shape: some RemoteShape) -> some RemoteView { shape.fill(paint) }
    let shorthand = RemoteDocument(width: 40, height: 20) {
      RemoteHStack(spacing: 0) {
        fill(.circle)
        fill(.ellipse)
      }
    }
    let explicit = RemoteDocument(width: 40, height: 20) {
      RemoteHStack(spacing: 0) {
        fill(RemoteCircle())
        fill(RemoteEllipse())
      }
    }

    #expect(try shorthand.encode() == explicit.encode())
  }

  @Test func circleAndEllipseFollowLiveFrameWidth() throws {
    let wideWidth: Float = 40
    let narrowWidth: Float = 14
    let circleHeight: Float = 20
    let ellipseHeight: Float = 16
    let widthName = "shapeWidth"
    let width = RemoteFloat(RemoteVariable(widthName, default: Double(wideWidth)))
    let paint = RemoteColor(red: 1, green: 0, blue: 0)
    let document = RemoteDocument(width: 104, height: 44) {
      RemoteHStack(alignment: .top, spacing: 12) {
        RemoteCircle.circle.fill(paint).frame(
          width: width, height: RemoteFloat(Double(circleHeight)))
        RemoteEllipse.ellipse.fill(paint).frame(
          width: width, height: RemoteFloat(Double(ellipseHeight)))
      }
      .frame(width: 104, height: 44, alignment: .topLeading)
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    func shapeValues(_ node: NativeSwiftNodeSnapshot) -> [[Float]] {
      node.commands.filter {
        $0.kind == NativeSwiftDrawKind.circle || $0.kind == NativeSwiftDrawKind.oval
      }.map(\.values) + node.children.flatMap(shapeValues)
    }

    let wide = [
      [wideWidth / 2, circleHeight / 2, circleHeight / 2], [0, 0, wideWidth, ellipseHeight],
    ]
    let narrow = [
      [narrowWidth / 2, circleHeight / 2, narrowWidth / 2], [0, 0, narrowWidth, ellipseHeight],
    ]
    #expect(try shapeValues(session.snapshot().root) == wide)
    #expect(session.setFloat(narrowWidth, for: widthName))
    #expect(try shapeValues(session.snapshot(timeSeconds: 1).root) == narrow)
    #expect(session.setFloat(wideWidth, for: widthName))
    #expect(try shapeValues(session.snapshot(timeSeconds: 2).root) == wide)
  }

  @Test func rectangleClipShorthandUsesTheExistingWireShape() throws {
    let red = RemoteColor(red: 1, green: 0, blue: 0).frame(width: 40, height: 20)
    let shorthand = RemoteDocument(width: 32, height: 16) {
      red.frame(width: 32, height: 16).clipShape(.rect)
    }
    let explicit = RemoteDocument(width: 32, height: 16) {
      red.frame(width: 32, height: 16).clipShape(RemoteRectangle())
    }

    let bytes = try shorthand.encode()
    #expect(try bytes == explicit.encode())
    let wire = try WireDocument.load(from: bytes)
    #expect(wire.operations.filter { $0.opCode == .clipRectModifierOperation }.count == 1)
  }

  @Test func pointBasedPathAndShadingUseTheExistingWireOperations() throws {
    let origin = CGPoint(x: 4, y: 5)
    let lineEnd = CGPoint(x: 15, y: 5)
    let quadEnd = CGPoint(x: 17, y: 13)
    let quadControl = CGPoint(x: 18, y: 5)
    let curveEnd = CGPoint(x: 4, y: 15)
    let curveFirstControl = CGPoint(x: 14, y: 15)
    let curveSecondControl = CGPoint(x: 10, y: 15)
    let points = RemotePath { path in
      path.move(to: origin)
      path.addLine(to: lineEnd)
      path.addQuadCurve(to: quadEnd, control: quadControl)
      path.addCurve(to: curveEnd, control1: curveFirstControl, control2: curveSecondControl)
      path.closeSubpath()
    }
    let numeric = RemotePath { path in
      path.move(to: Double(origin.x), Double(origin.y))
      path.addLine(to: Double(lineEnd.x), Double(lineEnd.y))
      path.addQuadCurve(
        to: Double(quadEnd.x), Double(quadEnd.y), control: Double(quadControl.x),
        Double(quadControl.y))
      path.addCurve(
        to: Double(curveEnd.x), Double(curveEnd.y), control1: Double(curveFirstControl.x),
        Double(curveFirstControl.y), control2: Double(curveSecondControl.x),
        Double(curveSecondControl.y))
      path.closeSubpath()
    }
    let paint = RemoteColor(red: 1, green: 0, blue: 0)
    func draw(_ context: RemoteGraphicsContext) {
      context.fill(points, with: .color(paint))
      context.stroke(points, with: .color(paint), lineWidth: 2)
    }
    let pointBased = RemoteDocument(width: 30, height: 20, displayScale: 2) {
      RemoteCanvas { context, _ in
        draw(context)
      }
    }
    let control = RemoteDocument(width: 30, height: 20, displayScale: 2) {
      RemoteCanvas { context, _ in
        context.fill(.path(numeric), with: paint)
        context.stroke(.path(numeric), with: paint, lineWidth: 2)
      }
    }
    #expect(try pointBased.encode() == control.encode())
  }

  @Test func aNullRectangleAndSegmentsWithoutAMoveRemainEmpty() {
    var path = RemotePath(CGRect.null)
    let point = CGPoint(x: 4, y: 5)
    path.addLine(to: point)
    path.addQuadCurve(to: point, control: .zero)
    path.addCurve(to: point, control1: .zero, control2: .zero)
    #expect(path.isEmpty)
    path.closeSubpath()
    let closed = path
    path.addLine(to: point)
    path.addQuadCurve(to: point, control: .zero)
    #expect(path == closed)
  }

  @Test func nonPositiveAndNonFinitePathStrokeWidthsDoNotDraw() throws {
    let empty = RemoteDocument(width: 20, height: 20) {
      RemoteCanvas { _, _ in }
    }
    let path = RemotePath(CGRect(x: 4, y: 4, width: 8, height: 8))
    let invalid = RemoteDocument(width: 20, height: 20) {
      RemoteCanvas { context, _ in
        let widths: [CGFloat] = [0, -1, .infinity, -.infinity, .nan]
        for width in widths {
          context.stroke(path, with: .color(.red), lineWidth: width)
        }
      }
    }
    #expect(try invalid.encode() == empty.encode())
  }

  @Test func pathShadingFollowsTheDocumentColor() throws {
    let initialColor = RemoteColorValue(red: 1, green: 0, blue: 0)
    let initialARGB: UInt32 = 0xFFFF_0000
    let updatedARGB: UInt32 = 0xFF00_00FF
    let ink = RemoteVariable("ink", default: initialColor)
    let fillPath = RemotePath(CGRect(x: 4, y: 4, width: 8, height: 8))
    let strokePath = RemotePath(CGRect(x: 20, y: 4, width: 8, height: 8))
    let document = RemoteDocument(width: 32, height: 16) {
      RemoteCanvas { context, _ in
        let shading = RemoteGraphicsContext.Shading.color(RemoteColor(ink))
        context.fill(fillPath, with: shading)
        context.stroke(strokePath, with: shading)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    func pathCommands(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot] {
      node.commands.filter { !$0.path.isEmpty } + node.children.flatMap(pathCommands)
    }
    let initial = pathCommands(try session.snapshot().root)
    #expect(initial.map(\.colorARGB) == [initialARGB, initialARGB])
    #expect(initial.last?.strokeWidth == 1)
    #expect(session.setColor(updatedARGB, for: "ink"))
    #expect(
      pathCommands(try session.snapshot().root).map(\.colorARGB) == [updatedARGB, updatedARGB])
  }

  @Test func canvasSizeBindingsBelongToLayoutContent() throws {
    let document = RemoteDocument(width: 80, height: 60) {
      RemoteCanvas { context, size in
        context.fill(.rect(size.bounds), with: RemoteColor(red: 1, green: 0, blue: 0))
      }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let canvas = try #require(operations.firstIndex { $0.opCode == .canvasContent })
    try #require(canvas >= 3)
    guard case .layoutContent(let layout) = operations[canvas - 3],
      case .componentValue(let width) = operations[canvas - 2],
      case .componentValue(let height) = operations[canvas - 1]
    else {
      Issue.record("Expected both size bindings inside the layout content before drawing.")
      return
    }
    #expect(width.componentId == layout.componentId && width.type == ComponentValue.width)
    #expect(height.componentId == layout.componentId && height.type == ComponentValue.height)
  }

  @Test func canvasTransformsPreserveUnitsAndDrawingOrder() throws {
    let displayScale = 2.0
    let offset = CGPoint(x: 12, y: 7)
    let scale = CGSize(width: 2, height: 3)
    let rect = RemoteRect(x: 4, y: 2, width: 7, height: 5)
    let document = RemoteDocument(width: 80, height: 60, displayScale: displayScale) {
      RemoteCanvas { context, _ in
        var transformed = context
        transformed.translateBy(x: offset.x, y: offset.y)
        transformed.fill(.rect(rect), with: .red)
        transformed.scaleBy(x: scale.width, y: scale.height)
        transformed.fill(.rect(rect), with: .red)
        context.fill(.rect(rect), with: .blue)
      }
    }

    let wire = try WireDocument.load(from: document.encode())
    let operations = wire.operations.filter {
      switch $0 {
      case .matrixSave, .matrixRestore, .matrixTranslate, .matrixScale, .drawRect: true
      default: false
      }
    }
    let drawRect = WireOperation.drawRect(
      DrawRect(left: 8, top: 4, right: 22, bottom: 14))
    #expect(
      operations == [
        .matrixSave(MatrixSave()),
        .matrixTranslate(
          MatrixTranslate(
            dx: Float(Double(offset.x) * displayScale), dy: Float(Double(offset.y) * displayScale))),
        drawRect,
        .matrixScale(MatrixScale(scaleX: Float(scale.width), scaleY: Float(scale.height))),
        drawRect,
        .matrixRestore(MatrixRestore()),
        drawRect,
      ])
  }

  @Test func canvasRotationsEncodeDegreesAtAnyDisplayScale() throws {
    let degrees = RemoteAngle(degrees: 90)
    let radians = RemoteAngle.radians(-Double.pi / 4)
    #expect(degrees.radians == .pi / 2)
    let negativeEighthTurn = -45.0
    #expect(radians.degrees == negativeEighthTurn)

    let document = RemoteDocument(width: 80, height: 60, displayScale: 2) {
      RemoteCanvas { context, _ in
        context.rotate(by: degrees)
        context.fill(.rect(RemoteRect(x: 4, y: 2, width: 7, height: 5)), with: .red)
        context.rotate(by: radians)
        context.fill(.rect(RemoteRect(x: 4, y: 2, width: 7, height: 5)), with: .red)
      }
    }
    let wire = try WireDocument.load(from: document.encode())
    let operations = wire.operations.filter {
      switch $0 {
      case .matrixSave, .matrixRestore, .matrixRotate, .drawRect: true
      default: false
      }
    }
    let rect = WireOperation.drawRect(DrawRect(left: 8, top: 4, right: 22, bottom: 14))
    #expect(
      operations == [
        .matrixSave(MatrixSave()), .matrixRotate(MatrixRotate(rotate: 90)), rect,
        .matrixRotate(MatrixRotate(rotate: -45)), rect, .matrixRestore(MatrixRestore()),
      ])
  }

  @Test func canvasRejectsANonFiniteRotation() {
    let document = RemoteDocument(width: 80, height: 60) {
      RemoteCanvas { context, _ in
        context.rotate(by: .radians(.nan))
        context.fill(.rect(RemoteRect(x: 4, y: 2, width: 7, height: 5)), with: .red)
      }
    }
    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document.encode() }
  }

  @Test func canvasPreservesTheRotationAfterManyFullTurns() throws {
    let degreesAfterOneMillionFullTurns = 360_000_090.0
    let document = RemoteDocument(width: 80, height: 60) {
      RemoteCanvas { context, _ in
        context.rotate(by: .degrees(degreesAfterOneMillionFullTurns))
        context.fill(.rect(RemoteRect(x: 4, y: 2, width: 7, height: 5)), with: .red)
      }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let rotations = operations.compactMap {
      if case .matrixRotate(let rotation) = $0 { rotation.rotate } else { nil }
    }
    #expect(rotations == [90])
  }

  @Test func canvasReappliesClipAfterDrawingFromItsParentContext() throws {
    let path = rectangularPath(x: 2, y: 3, width: 15, height: 10)
    let rect = RemoteRect(x: 4, y: 2, width: 7, height: 5)
    let document = RemoteDocument(width: 80, height: 60, displayScale: 2) {
      RemoteCanvas { context, _ in
        var clipped = context
        clipped.translateBy(x: 10, y: 6)
        clipped.clip(to: path)
        clipped.fill(.rect(rect), with: .red)
        context.fill(.rect(rect), with: .blue)
        clipped.fill(.rect(rect), with: .red)
      }
    }
    let wire = try WireDocument.load(from: document.encode())
    let declarations = wire.operations.compactMap {
      if case .pathData(let pathDeclaration) = $0 { pathDeclaration } else { nil }
    }
    try #require(declarations.count == 1)
    let pathID = declarations[0].pathId
    #expect(declarations[0].winding == PathData.winding)
    #expect(Array(declarations[0].pathData.dropFirst().prefix(2)) == [4, 6])

    let actions = wire.operations.filter {
      switch $0 {
      case .matrixSave, .matrixRestore, .matrixTranslate, .clipPath, .drawRect: true
      default: false
      }
    }
    let clips = actions.compactMap { if case .clipPath(let clip) = $0 { clip } else { nil } }
    #expect(clips.map(\.pathId) == [pathID, pathID])
    #expect(clips.map(\.regionOp) == [ClipPath.intersect, ClipPath.intersect])
    #expect(
      actions.map(\.opCode) == [
        .matrixSave, .matrixTranslate, .clipPath, .drawRect, .matrixRestore, .drawRect,
        .matrixSave, .matrixTranslate, .clipPath, .drawRect, .matrixRestore,
      ])
  }

  @Test func canvasSiblingContextsReuseTheirSharedClip() throws {
    let path = rectangularPath(x: 2, y: 3, width: 15, height: 10)
    let rect = RemoteRect(x: 4, y: 2, width: 7, height: 5)
    let siblingCount = 8
    let document = RemoteDocument(width: 80, height: 60) {
      RemoteCanvas { context, _ in
        var clipped = context
        clipped.translateBy(x: 10, y: 6)
        clipped.clip(to: path)
        for offset in 1...siblingCount {
          var sibling = clipped
          sibling.translateBy(x: RemoteFloat(Double(offset)), y: 0)
          sibling.fill(.rect(rect), with: .red)
        }
        clipped.fill(.rect(rect), with: .red)
        context.fill(.rect(rect), with: .blue)
      }
    }

    let operations = try WireDocument.load(from: document.encode()).operations
    let actions = operations.map(\.opCode).filter {
      switch $0 {
      case .matrixSave, .matrixRestore, .matrixTranslate, .clipPath, .drawRect: true
      default: false
      }
    }
    let sibling: [OpCode] = [.matrixSave, .matrixTranslate, .drawRect, .matrixRestore]
    #expect(
      actions == [.matrixSave, .matrixTranslate, .clipPath]
        + (1...siblingCount).flatMap { _ in sibling }
        + [.drawRect, .matrixRestore, .drawRect])
  }
}

#if canImport(AppKit) || os(iOS)
  import CoreGraphics
  import SwiftUI

  @MainActor
  @Suite struct SwiftUICanvasParityTests {
    @available(iOS 16, macOS 13, *)
    @Test func circleAndEllipseFactoriesMatchSwiftUIGeometry() async throws {
      let red = RemoteColor(red: 1, green: 0, blue: 0)
      let blue = RemoteColor(red: 0, green: 0, blue: 1)
      let appleRed = Color(red: 1, green: 0, blue: 0)
      let appleBlue = Color(red: 0, green: 0, blue: 1)
      func remoteFill(_ shape: some RemoteShape, _ color: RemoteColor) -> some RemoteView {
        shape.fill(color)
      }
      func appleFill(_ shape: some Shape, _ color: Color) -> some View { shape.fill(color) }
      let document = RemoteDocument(width: 92, height: 84) {
        RemoteVStack(alignment: .leading, spacing: 8) {
          RemoteHStack(alignment: .top, spacing: 12) {
            remoteFill(.circle, red).frame(width: 40, height: 16)
            remoteFill(.ellipse, blue).frame(width: 30, height: 22)
          }
          RemoteHStack(alignment: .top, spacing: 12) {
            remoteFill(.circle, red).frame(width: 16, height: 40)
            remoteFill(.ellipse, blue).frame(width: 22, height: 30)
          }
        }
        .frame(width: 92, height: 84, alignment: .topLeading)
        .background(RemoteColor.black)
      }
      let reference = VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .top, spacing: 12) {
          appleFill(.circle, appleRed).frame(width: 40, height: 16)
          appleFill(.ellipse, appleBlue).frame(width: 30, height: 22)
        }
        HStack(alignment: .top, spacing: 12) {
          appleFill(.circle, appleRed).frame(width: 16, height: 40)
          appleFill(.ellipse, appleBlue).frame(width: 22, height: 30)
        }
      }
      .frame(width: 92, height: 84, alignment: .topLeading)
      .background(Color.black)

      let bounds = try await matchingBounds("shape-factories", document, reference)
      #expect(bounds.red == CGRect(x: 0, y: 0, width: 28, height: 58))
      #expect(bounds.blue == CGRect(x: 28, y: 0, width: 54, height: 60))
    }

    private let size = CGSize(width: 80, height: 60)
    private let mark = CGRect(x: 4, y: 2, width: 7, height: 5)
    private let red = Color(red: 1, green: 0, blue: 0)
    private let blue = Color(red: 0, green: 0, blue: 1)

    @available(iOS 16, macOS 13, *)
    @Test func nestedRectangleClipShorthandMatchesSwiftUI() async throws {
      let red = RemoteColor(red: 1, green: 0, blue: 0)
      let blue = RemoteColor(red: 0, green: 0, blue: 1)
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteZStack(alignment: .topLeading) {
          red.frame(width: 60, height: 40)
            .frame(width: 44, height: 27, alignment: .topLeading)
            .clipShape(.rect)
            .offset(x: 12, y: 5)
          blue.frame(width: 8, height: 9).offset(x: 2, y: 30)
        }
        .frame(width: 52, height: 36, alignment: .topLeading)
        .clipShape(.rect)
        .offset(x: 5, y: 4)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(RemoteColor(red: 0, green: 0, blue: 0))
      }
      let reference = ZStack(alignment: .topLeading) {
        self.red.frame(width: 60, height: 40)
          .frame(width: 44, height: 27, alignment: .topLeading)
          .clipShape(.rect)
          .offset(x: 12, y: 5)
        self.blue.frame(width: 8, height: 9).offset(x: 2, y: 30)
      }
      .frame(width: 52, height: 36, alignment: .topLeading)
      .clipShape(.rect)
      .offset(x: 5, y: 4)
      .frame(width: size.width, height: size.height, alignment: .topLeading)
      .background(Color.black)

      let bounds = try await matchingBounds("layout-rectangle-clip", document, reference)
      #expect(bounds.red == CGRect(x: 17, y: 9, width: 40, height: 27))
      #expect(bounds.blue == CGRect(x: 7, y: 34, width: 8, height: 6))
    }

    @available(iOS 16, macOS 13, *)
    @Test func pointBasedPathsMatchSwiftUICanvasGeometry() async throws {
      let start = CGPoint(x: 10, y: 10)
      let topRight = CGPoint(x: 40, y: 10)
      let right = CGPoint(x: 40, y: 30)
      let bottom = CGPoint(x: 20, y: 35)
      let bottomLeft = CGPoint(x: 10, y: 35)
      let quad = CGPoint(x: 36, y: 20)
      let firstControl = CGPoint(x: 36, y: 35)
      let secondControl = CGPoint(x: 28, y: 35)
      let outline = CGRect(x: 55, y: 10, width: 12, height: 15)
      let strokeWidth: CGFloat = 2
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteCanvas { context, _ in
          let path = RemotePath { path in
            path.move(to: start)
            path.addLine(to: topRight)
            path.addQuadCurve(to: right, control: quad)
            path.addCurve(to: bottom, control1: firstControl, control2: secondControl)
            path.addLine(to: bottomLeft)
            path.closeSubpath()
          }
          context.fill(path, with: .color(RemoteColor(red: 1, green: 0, blue: 0)))
          context.stroke(
            RemotePath(outline), with: .color(RemoteColor(red: 0, green: 0, blue: 1)),
            lineWidth: strokeWidth)
        }
        .frame(width: size.width, height: size.height)
      }
      let reference = Canvas { context, _ in
        let path = Path { path in
          path.move(to: start)
          path.addLine(to: topRight)
          path.addQuadCurve(to: right, control: quad)
          path.addCurve(to: bottom, control1: firstControl, control2: secondControl)
          path.addLine(to: bottomLeft)
          path.closeSubpath()
        }
        context.fill(path, with: .color(red))
        context.stroke(Path(outline), with: .color(blue), lineWidth: strokeWidth)
      }
      .frame(width: size.width, height: size.height)
      let bounds = try await matchingBounds("canvas-point-path", document, reference)
      #expect(bounds.red == CGRect(x: 10, y: 10, width: 30, height: 25))
      #expect(bounds.blue == outline.insetBy(dx: -strokeWidth / 2, dy: -strokeWidth / 2))
    }

    @Test func angleUnitsAndCodingAgreeWithApple() throws {
      var remote = RemoteAngle()
      var apple = Angle()
      #expect(remote == .zero && apple == .zero)
      remote.radians = .pi / 3
      apple.radians = .pi / 3
      #expect(remote.degrees == apple.degrees)
      remote.degrees = -37
      apple.degrees = -37
      #expect(remote.radians == apple.radians)
      #expect(remote < .zero && apple < .zero)

      if #available(iOS 26, macOS 26, *) {
        let remoteJSON = try JSONEncoder().encode(remote)
        let appleJSON = try JSONEncoder().encode(apple)
        #expect(remoteJSON == appleJSON)
        #expect(try JSONDecoder().decode(RemoteAngle.self, from: appleJSON) == remote)
      }
    }

    @available(iOS 16, macOS 13, *)
    @Test func copiedCanvasContextTransformsOnlyItsDraws() async throws {
      let offset = CGPoint(x: 20, y: 9)
      let scale = CGSize(width: 2, height: 3)
      let rect = remoteMark
      let remoteRed = RemoteColor(red: 1, green: 0, blue: 0)
      let remoteBlue = RemoteColor(red: 0, green: 0, blue: 1)
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteCanvas { context, _ in
          var transformed = context
          transformed.translateBy(x: offset.x, y: offset.y)
          transformed.scaleBy(x: scale.width, y: scale.height)
          transformed.fill(.rect(rect), with: remoteRed)
          context.fill(.rect(rect), with: remoteBlue)
        }
        .frame(width: size.width, height: size.height)
      }
      let reference = Canvas { context, _ in
        var transformed = context
        transformed.translateBy(x: offset.x, y: offset.y)
        transformed.scaleBy(x: scale.width, y: scale.height)
        transformed.fill(Path(mark), with: .color(red))
        context.fill(Path(mark), with: .color(blue))
      }
      .frame(width: size.width, height: size.height)

      let bounds = try await matchingBounds("canvas-transform-copy", document, reference)
      #expect(
        bounds.red
          == mark.applying(
            CGAffineTransform(translationX: offset.x, y: offset.y).scaledBy(
              x: scale.width, y: scale.height)))
      #expect(bounds.blue == mark)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: [90.0, -90.0, 360_000_090.0])
    func copiedCanvasContextRotatesAboutItsTranslatedOrigin(degrees: Double) async throws {
      let offset = CGPoint(x: 35, y: 24)
      let angle = RemoteAngle.degrees(degrees)
      let rect = remoteMark
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteCanvas { context, _ in
          var rotated = context
          rotated.translateBy(x: offset.x, y: offset.y)
          rotated.rotate(by: angle)
          rotated.fill(.rect(rect), with: RemoteColor(red: 1, green: 0, blue: 0))
          context.fill(.rect(rect), with: RemoteColor(red: 0, green: 0, blue: 1))
        }
        .frame(width: size.width, height: size.height)
      }
      let reference = Canvas { context, _ in
        var rotated = context
        rotated.translateBy(x: offset.x, y: offset.y)
        rotated.rotate(by: .degrees(degrees))
        rotated.fill(Path(mark), with: .color(red))
        context.fill(Path(mark), with: .color(blue))
      }
      .frame(width: size.width, height: size.height)

      let fixture =
        switch degrees {
        case 90: "canvas-rotate-clockwise"
        case -90: "canvas-rotate-counterclockwise"
        default: "canvas-rotate-many-turns"
        }
      let bounds = try await matchingBounds(fixture, document, reference)
      let expected = CGRect(x: degrees > 0 ? 28 : 37, y: degrees > 0 ? 28 : 13, width: 5, height: 7)
      #expect(bounds.red == expected)
      #expect(bounds.blue == mark)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: [false, true])
    func copiedCanvasContextIntersectsClipsInTheirOwnCoordinateSpaces(drawsSibling: Bool)
      async throws
    {
      let firstPath = rectangularPath(x: 0, y: 0, width: 40, height: 25)
      let secondPath = rectangularPath(x: 8, y: -10, width: 35, height: 30)
      let rect = remoteMark
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteCanvas { context, _ in
          var shared = context
          shared.translateBy(x: 10, y: 5)
          shared.clip(to: firstPath)
          var clipped = shared
          clipped.translateBy(x: 4, y: 6)
          clipped.clip(to: secondPath)
          clipped.fill(
            .rect(RemoteRect(x: -20, y: -20, width: 80, height: 65)),
            with: RemoteColor(red: 1, green: 0, blue: 0))
          if drawsSibling {
            var sibling = shared
            sibling.translateBy(x: -8, y: 0)
            sibling.fill(.rect(rect), with: RemoteColor(red: 0, green: 0, blue: 1))
          }
          context.fill(.rect(rect), with: RemoteColor(red: 0, green: 0, blue: 1))
        }
        .frame(width: size.width, height: size.height)
      }
      let reference = Canvas { context, _ in
        var shared = context
        shared.translateBy(x: 10, y: 5)
        shared.clip(to: Path(CGRect(x: 0, y: 0, width: 40, height: 25)))
        var clipped = shared
        clipped.translateBy(x: 4, y: 6)
        clipped.clip(to: Path(CGRect(x: 8, y: -10, width: 35, height: 30)))
        clipped.fill(Path(CGRect(x: -20, y: -20, width: 80, height: 65)), with: .color(red))
        if drawsSibling {
          var sibling = shared
          sibling.translateBy(x: -8, y: 0)
          sibling.fill(Path(mark), with: .color(blue))
        }
        context.fill(Path(mark), with: .color(blue))
      }
      .frame(width: size.width, height: size.height)

      let fixture = drawsSibling ? "canvas-intersect-siblings" : "canvas-intersect-copies"
      let bounds = try await matchingBounds(fixture, document, reference)
      #expect(bounds.red == CGRect(x: 22, y: 5, width: 28, height: 25))
      #expect(bounds.blue == (drawsSibling ? CGRect(x: 4, y: 2, width: 9, height: 10) : mark))
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: [false, true])
    func canvasTranslationReadsEachCanvasLiveSize(usesAdaptiveColor: Bool) async throws {
      let rect = remoteMark
      let remoteColor = usesAdaptiveColor ? .red : RemoteColor(red: 1, green: 0, blue: 0)
      let appleColor = usesAdaptiveColor ? .red : red
      let canvas = RemoteCanvas { context, size in
        context.translateBy(x: size.center.x, y: size.center.y)
        context.fill(.rect(rect), with: remoteColor)
      }
      for canvasSize in [CGSize(width: 40, height: 24), size] {
        let document = RemoteDocument(width: size.width, height: size.height) {
          canvas
            .frame(width: canvasSize.width, height: canvasSize.height)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        let reference = Canvas { context, size in
          context.translateBy(x: size.width / 2, y: size.height / 2)
          context.fill(Path(mark), with: .color(appleColor))
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .frame(width: size.width, height: size.height, alignment: .topLeading)

        let paint = usesAdaptiveColor ? "adaptive" : "rgb"
        let fixture = "canvas-live-size-\(paint)-\(Int(canvasSize.width))"
        let bounds = try await matchingBounds(fixture, document, reference)
        #expect(bounds.red == mark.offsetBy(dx: canvasSize.width / 2, dy: canvasSize.height / 2))
      }
    }

    private var remoteMark: RemoteRect {
      RemoteRect(
        x: RemoteFloat(Double(mark.origin.x)), y: RemoteFloat(Double(mark.origin.y)),
        width: RemoteFloat(Double(mark.width)), height: RemoteFloat(Double(mark.height)))
    }

    @available(iOS 16, macOS 13, *)
    private func matchingBounds(
      _ fixture: String, _ document: RemoteDocument, _ reference: some View
    ) async throws
      -> (red: CGRect, blue: CGRect)
    {
      let renderer = ImageRenderer(
        content: reference.environment(\.layoutDirection, .leftToRight)
          .environment(\.colorScheme, .light))
      renderer.scale = 1
      let expected = try #require(renderer.cgImage)
      let documentBytes = Data(try document.encode())
      let actual = try await SwiftUIParityArtifacts.render(
        documentBytes, size: CGSize(width: document.width, height: document.height))
      try SwiftUIParityArtifacts.record(
        fixture, document: documentBytes, reference: expected, rendered: actual)
      let expectedBounds = try colorBounds(expected)
      let actualBounds = try colorBounds(actual)
      #expect(actualBounds.red == expectedBounds.red)
      #expect(actualBounds.blue == expectedBounds.blue)
      return actualBounds
    }

    private func colorBounds(_ image: CGImage) throws -> (red: CGRect, blue: CGRect) {
      let channels = 4
      let stride = image.width * channels
      let bitsPerComponent = 8
      var bytes = [UInt8](repeating: 0, count: stride * image.height)
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: bitsPerComponent, bytesPerRow: stride,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      let dominant: UInt8 = 150
      let other: UInt8 = 100
      var red = CGRect.null
      var blue = CGRect.null
      for y in 0..<image.height {
        for x in 0..<image.width {
          let index = y * stride + x * channels
          let pixel = CGRect(x: x, y: y, width: 1, height: 1)
          if bytes[index] > dominant, bytes[index + 1] < other, bytes[index + 2] < other {
            red = red.union(pixel)
          }
          if bytes[index + 2] > dominant, bytes[index + 1] < other, bytes[index] < other {
            blue = blue.union(pixel)
          }
        }
      }
      return (red, blue)
    }
  }
#endif
