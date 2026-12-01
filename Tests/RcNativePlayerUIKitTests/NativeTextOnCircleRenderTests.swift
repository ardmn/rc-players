import CoreGraphics
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

#if canImport(UIKit)
  import UIKit

  @testable import RcNativePlayerUIKit
#elseif canImport(AppKit)
  import AppKit

  @testable import RcNativePlayerUIKit
#endif

/// `DrawTextOnCircle` (op 57) end to end on AppKit (`swift test`) and UIKit (iOS simulator): each
/// case of the Kotlin `RcTextOnCircleRenderTest` on its documents, and the AndroidX
/// `RcPlayerDrawTextOnCircleTest` ports. Assertions are geometric: a wrong arc still draws glyphs.
@MainActor @Suite struct NativeTextOnCircleRenderTests {
  private typealias Documents = NativeTestDocuments
  private typealias Alignment = NativeSwiftTextOnCircleAlignment
  private typealias Placement = NativeSwiftTextOnCirclePlacement
  private nonisolated static let size = Documents.textOnCircleSize
  private nonisolated static let center = Documents.textOnCircleCenter
  private nonisolated static let radius = Documents.textOnCircleRadius
  /// Ink this far from the ring is nowhere near it: the string is 18 pt, so even a glyph's far edge
  /// sits well inside this band.
  private nonisolated static let farFromRingPoints: Float = 24
  /// The band `Ink.pixelsOnRing` counts in.
  private nonisolated static let nearRingPoints: Float = 16
  /// `Ink.ringSignature`'s buckets around the ring, as the Kotlin test's.
  private nonisolated static let ringBuckets = 36
  private nonisolated static let degreesPerRadian = 180 / Double.pi
  /// The float ids the variable-geometry documents define.
  private nonisolated static let centerID = 50
  private nonisolated static let radiusID = 51
  private nonisolated static let angleID = 52
  private nonisolated static let warpID = 53
  /// A one-point pen, and a text scale whose glyph stems are several pens wide.
  private nonisolated static let outlineStrokeWidth: Float = 1
  private nonisolated static let outlineTextScale: Float = 3

  @Test func glyphsLandOnTheNamedRingAndNowhereElse() throws {
    let ink = try render(Documents.textOnCircle(alignment: Alignment.center))

    #expect(ink.pixelsOnRing > 0, "nothing drew on the ring the operation names")
    #expect(
      ink.count { $0 < Self.radius - Self.farFromRingPoints } == 0,
      "ink landed well inside the ring")
    #expect(
      ink.count { $0 > Self.radius + Self.farFromRingPoints } == 0,
      "ink landed well outside the ring")
  }

  /// A stroke paint outlines the circle's glyphs, as the Kotlin player draws text in the paint's
  /// style: at a size whose stems are far wider than the pen, the outline inks less than the fill.
  @Test func aStrokePaintOutlinesTheCircleString() throws {
    let textSize = Documents.textOnCircleTextSize * Self.outlineTextScale
    let filled = try render(Documents.textOnCircle(textSize: textSize))
    let outlined = try render(
      Documents.textOnCircle(textSize: textSize, labelStrokeWidth: Self.outlineStrokeWidth))

    let filledInk = filled.count { _ in true }
    let outlinedInk = outlined.count { _ in true }
    #expect(outlinedInk > 0, "the outline drew nothing")
    #expect(outlinedInk < filledInk, "the stroke paint filled the glyphs")
  }

  /// START pins the string's leading edge at the start angle and END its trailing edge, so the
  /// two cannot put ink in the same places: that difference is the whole alignment arithmetic.
  @Test func alignmentMovesTheStringAroundTheRingWithoutLeavingIt() throws {
    let start = try render(Documents.textOnCircle(alignment: Alignment.start))
    let end = try render(Documents.textOnCircle(alignment: Alignment.end))

    #expect(start.pixelsOnRing > 0 && end.pixelsOnRing > 0)
    #expect(
      start.ringSignature != end.ringSignature,
      "START and END put the string in the same place; the alignment offset is not applied")
    #expect(start.count { $0 < Self.radius - Self.farFromRingPoints } == 0)
    #expect(end.count { $0 < Self.radius - Self.farFromRingPoints } == 0)
  }

  /// Deliberately not CENTER: a centred string straddles the start angle whichever way it travels,
  /// so this would pass on a renderer that ignored placement. Pinned at its start, the two run
  /// opposite ways.
  @Test func insidePlacementRunsTheOtherWayRoundTheRing() throws {
    let outside = try render(
      Documents.textOnCircle(alignment: Alignment.start, placement: Placement.outside))
    let inside = try render(
      Documents.textOnCircle(alignment: Alignment.start, placement: Placement.inside))

    #expect(outside.pixelsOnRing > 0 && inside.pixelsOnRing > 0)
    #expect(
      outside.ringSignature != inside.ringSignature,
      "OUTSIDE and INSIDE drew identically; the sweep is not being negated")
  }

  /// The radius can be a variable a live document animates through zero; dividing the text width by
  /// it would be an infinite sweep, so the renderer declines instead.
  @Test func aNonPositiveRadiusDrawsNothingRatherThanThrowing() throws {
    let ink = try render(Documents.textOnCircle(radius: .literal(0), warp: .literal(0)))

    #expect(ink.pixels.isEmpty)
  }

  /// Every geometry field may be a float variable (`width / 2` in `RemoteTimeText`), not only a
  /// literal; each resolves through the document's floats.
  @Test func variableGeometryDrawsWhatTheSameLiteralsDraw() throws {
    let literal = try render(Documents.textOnCircle())
    let variable = try render(Self.everyGeometryFieldAsAVariable())

    #expect(literal.pixelsOnRing > 0)
    #expect(literal.ringSignature == variable.ringSignature)
    #expect(literal.pixels.count == variable.pixels.count)
  }

  /// A variable nothing has written yet is not a number, as in the Kotlin player (`resolve` falls
  /// back to the word itself): the draw is skipped rather than made at the origin.
  @Test func anUnresolvedCentreDrawsNothingRatherThanThrowing() throws {
    let document = Documents.textOnCircle(
      center: .variable(Self.centerID), startAngle: .literal(Self.angleInFrameFromTheOrigin))

    #expect(try render(document).pixels.isEmpty)
  }

  /// A circle that cannot be drawn keeps its command in the frame, so the canvas keeps its view,
  /// but with finite values that describe no circle: neither the hosts' finite-geometry budget
  /// nor their draw sees a NaN.
  @Test(arguments: documentsWhoseCircleCannotBeDrawn)
  func aCircleThatCannotBeDrawnStaysInTheFrameAndDrawsNothing(
    documentWithNoCircle: DocumentWhoseCircleCannotBeDrawn
  ) throws {
    let commands = try Self.circleCommands(
      in: NativeSwiftDocumentSession.open(data: documentWithNoCircle.wireBytes))

    #expect(commands.count == 1)
    #expect(commands.allSatisfy { NativeSwiftTextOnCircle(drawing: $0) == nil })
    #expect(commands.allSatisfy { $0.values.allSatisfy(\.isFinite) })
  }

  /// The command of a circle that can be drawn carries its circle, string and text size to the
  /// host.
  @Test func aCircleThatCanBeDrawnCarriesItsCircleAndString() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Documents.textOnCircle(alignment: Alignment.end))

    let command = try #require(try Self.circleCommands(in: session).first)

    let circle = try #require(NativeSwiftTextOnCircle(drawing: command))
    #expect(circle.radius == Self.radius && circle.alignment == Alignment.end)
    #expect(command.text == Documents.textOnCircleText)
    #expect(command.textSize == Documents.textOnCircleTextSize)
  }

  /// A live document can move the radius through zero and back: the command stays in the frame
  /// and draws nothing while the circle is empty, then draws at the new radius; nothing about the
  /// empty frame sticks.
  @Test func aRadiusThatPassesThroughZeroStopsTheDrawAndBringsItBack() throws {
    let session = try Self.sessionWithANamedRadius()
    let newRadius: Float = 50
    #expect(try Self.circles(in: session).map(\.radius) == [Self.radius])

    #expect(session.setFloat(-Documents.textOnCircleWarp, for: Self.radiusName))
    #expect(try Self.circles(in: session).isEmpty, "an empty circle still drew")
    #expect(
      try Self.circleCommands(in: session).count == 1,
      "the canvas lost its command, so its view is rebuilt")

    #expect(session.setFloat(newRadius, for: Self.radiusName))
    #expect(
      try Self.circles(in: session).map(\.radius) == [newRadius + Documents.textOnCircleWarp])
  }

  /// The player's own ids are not document variables: a circle pinned to the clock still draws
  /// when the host supplies no wall clock, at the 0 the core reads an unloaded clock as, where
  /// the Kotlin player (which always loads its clock) draws it at the time.
  @Test func aCirclePinnedToAnUnloadedClockStillDraws() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Documents.textOnCircle(
        startAngle: .variable(NativeSwiftSystemVariables.timeInSeconds)))

    let circles = try Self.circles(in: session)

    #expect(circles.map(\.startAngle) == [0])
  }

  #if canImport(UIKit)
    /// A canvas typesets its circle string once while it redraws unchanged, again when the string
    /// changes, and drops a string a whole redraw did not draw.
    @Test func aRedrawnCanvasTypesetsItsCircleStringOnlyWhenItChanges() throws {
      let label = try Self.circleCommands(in: Documents.textOnCircle(text: "REMOTE COMPOSE"))
      let clock = try Self.circleCommands(in: Documents.textOnCircle(text: "12:45"))
      let canvas = NativeCanvasView(
        commands: label, images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets())
      canvas.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
      let typesetCount = { canvas.typesetCircleStrings.typesetCount }

      Self.redraw(canvas, times: 3)
      #expect(typesetCount() == 1, "an unchanged string was typeset again")
      canvas.update(commands: clock, images: [:], fontNames: [:])
      Self.redraw(canvas, times: 2)
      #expect(typesetCount() == 2)
      canvas.update(commands: label, images: [:], fontNames: [:])
      Self.redraw(canvas, times: 1)
      #expect(typesetCount() == 3, "a string no redraw drew was kept")
    }

    /// Draws `canvas` into an offscreen image `times` times, as its layer would.
    private static func redraw(_ canvas: NativeCanvasView, times: Int) {
      let renderer = UIGraphicsImageRenderer(bounds: canvas.bounds)
      for _ in 0..<times { _ = renderer.image { _ in canvas.draw(canvas.bounds) } }
    }

    /// The canvas commands of `document`'s `textOnCircle` draws.
    private static func circleCommands(in document: Data) throws -> [NativeDrawCommand] {
      try circleCommands(in: NativeSwiftDocumentSession.open(data: document))
        .map { NativeDrawCommand($0) }
    }

  #elseif canImport(AppKit)
    /// An AppKit canvas typesets its circle string once while it redraws unchanged, again when the
    /// string changes, and drops a string a whole redraw did not draw.
    @Test func aRedrawnAppKitCanvasTypesetsItsCircleStringOnlyWhenItChanges() throws {
      let label = try Self.circleCommands(in: Documents.textOnCircle(text: "REMOTE COMPOSE"))
      let clock = try Self.circleCommands(in: Documents.textOnCircle(text: "12:45"))
      let canvas = NativeMacCanvasView(
        commands: label, images: [:], conformanceFontName: nil,
        offscreenTargets: NativeOffscreenTargets())
      canvas.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
      let typesetCount = { canvas.typesetCircleStrings.typesetCount }

      try Self.redraw(canvas, times: 3)
      #expect(typesetCount() == 1, "an unchanged string was typeset again")
      canvas.update(commands: clock)
      try Self.redraw(canvas, times: 2)
      #expect(typesetCount() == 2)
      canvas.update(commands: label)
      try Self.redraw(canvas, times: 1)
      #expect(typesetCount() == 3, "a string no redraw drew was kept")
    }

    /// Draws `canvas` into an offscreen bitmap `times` times, as its window would.
    private static func redraw(_ canvas: NSView, times: Int) throws {
      let bitmap = try #require(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
      for _ in 0..<times { canvas.cacheDisplay(in: canvas.bounds, to: bitmap) }
    }

    /// The `textOnCircle` commands of `document`'s first frame.
    private static func circleCommands(in document: Data) throws
      -> [NativeSwiftDrawCommandSnapshot]
    {
      try circleCommands(in: NativeSwiftDocumentSession.open(data: document))
    }
  #endif

  #if canImport(UIKit)
    /// A stroked circle string keeps its colour's own alpha in the outline as in the fill: the
    /// canvas has already put the paint alpha on the context. Both alphas are any partial value.
    @Test func aStrokedCircleStringAppliesThePaintAlphaOnce() throws {
      let halfTransparentRedARGB: UInt32 = 0x80ff_0000
      let colorAlpha = CGFloat(halfTransparentRedARGB >> Self.argbAlphaShift) / Self.byteMaximum
      let command = Self.strokedCircleCommand(colorARGB: halfTransparentRedARGB, paintAlpha: 0.25)

      let attributes = Self.textAttributes(of: command)

      let fill = try #require(attributes[.foregroundColor] as? UIColor)
      let stroke = try #require(attributes[.strokeColor] as? UIColor)
      #expect(abs(fill.cgColor.alpha - colorAlpha) < Self.alphaTolerance)
      #expect(abs(stroke.cgColor.alpha - colorAlpha) < Self.alphaTolerance)
    }
  #endif

  /// An infinite circle text size is capped as a paint's is (`cappedTextSize`), so the frame
  /// draws rather than being refused, and the font never sees it.
  @Test func anInfiniteCircleTextSizeIsCappedAsAPaintsIs() throws {
    let document = Documents.textOnCircle(textSize: .infinity)

    try hostFrame(document)
    #if canImport(UIKit)
      #expect(
        try Self.circleCommands(in: document).map(\.textSize)
          == [CGFloat(NativeSwiftTextSnapshot.maximumSize)])
    #elseif canImport(AppKit)
      let command = try #require(try Self.circleCommands(in: document).first)
      let canvas = NativeMacCanvasView(
        commands: [command], images: [:], conformanceFontName: nil,
        offscreenTargets: NativeOffscreenTargets())
      let string = try #require(canvas.textString(command))
      let font = try #require(string.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
      #expect(font.pointSize == CGFloat(NativeSwiftTextSnapshot.maximumSize))
    #endif
  }

  /// The circle's string is typeset every frame, so it spends the frame's text budget as a text
  /// component's string does: a document's string once a frame however often it is drawn, and on
  /// UIKit, whose limits a test sets, a string over the budget refuses the frame.
  @Test func theCircleStringSpendsTheFrameTextBudget() throws {
    #if canImport(UIKit)
      let text = Documents.textOnCircleText
      let document = Documents.textOnCircle(text: text)

      try hostFrame(document, textBudget: text.utf8.count)
      #expect(throws: RemoteComposeNativeLimitError.self) {
        try hostFrame(document, textBudget: text.utf8.count - 1)
      }
    #elseif canImport(AppKit)
      // The AppKit policy has the default limits: a document's string counts once a frame
      // however often a canvas draws it, as AndroidX draws a label any number of times.
      let text = String(repeating: "x", count: nativeSwiftMaximumStringBytes)
      let drawsPastTheBudgetIfEachCounted =
        RemoteComposeNativeExecutionLimits.default.maximumTextBytes / text.utf8.count + 1

      let document = Documents.textOnCircle(text: text, drawCount: drawsPastTheBudgetIfEachCounted)
      let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()

      let report = try NativeMacPolicy.evaluate(snapshot, compatibility: .compatible)

      #expect(report.budget.textBytes == text.utf8.count)
    #endif
  }

  /// Opt-in: when `RC_TEXT_ON_CIRCLE_OUT` names a directory, writes this host's render of the
  /// Kotlin evidence dial without and with its label, and the labelled dial's document.
  @Test func writesTheEvidencePair() throws {
    guard let out = ProcessInfo.processInfo.environment["RC_TEXT_ON_CIRCLE_OUT"] else { return }
    let directory = URL(fileURLWithPath: out, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let scenes: [(String, Documents.TextOnCircleScene)] = [
      ("dial", .dial), ("dial-text-on-circle", .labelledDial),
    ]
    for (name, scene) in scenes {
      let document = Documents.textOnCircle(scene)
      try document.write(to: directory.appendingPathComponent("\(name).rc"))
      try png(document)
        .write(to: directory.appendingPathComponent("\(Self.platform)-\(name).png"))
    }
  }

  // MARK: - AndroidX RcPlayerDrawTextOnCircleTest

  // Ported from AndroidX `RcPlayerDrawTextOnCircleTest` (Apache 2.0), revision 66ea9cc4:
  // https://github.com/androidx/androidx/blob/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerDrawTextOnCircleTest.kt
  // Its document, band and thresholds are the source's; only the canvas side is this suite's.

  /// Literal geometry: red text drawn along the top of the circle, above it.
  @Test func literalGeometryDrawsTextAlongTopOfCircle() throws {
    let side = Float(Self.size)
    let document = Self.androidXTextOnCircle(
      center: .literal(side / 2), radius: .literal(side / 4))

    #expect(try redPixelsAboveTopOfCircle(document) > Self.androidXMinimumRedPixels)
  }

  /// As `RemoteTimeText` does: the geometry is float expressions over the canvas size.
  @Test func expressionGeometryDrawsTextAlongTopOfCircle() throws {
    let document = Self.androidXTextOnCircle(
      center: Self.canvasSideExpression(.width, NativeSwiftFloatOperator.div, 2),
      centerY: Self.canvasSideExpression(.height, NativeSwiftFloatOperator.div, 2),
      radius: Self.canvasSideExpression(.width, NativeSwiftFloatOperator.div, 4))

    #expect(try redPixelsAboveTopOfCircle(document) > Self.androidXMinimumRedPixels)
  }

  /// An empty circle (`width * 0`) draws nothing rather than dividing by zero. The source checks
  /// only its band, which a tiny circle's text misses; the whole frame is checked as well.
  @Test func zeroRadiusDrawsNothing() throws {
    let document = Self.androidXTextOnCircle(
      center: Self.canvasSideExpression(.width, NativeSwiftFloatOperator.div, 2),
      centerY: Self.canvasSideExpression(.height, NativeSwiftFloatOperator.div, 2),
      radius: Self.canvasSideExpression(.width, NativeSwiftFloatOperator.mul, 0))

    #expect(try redPixelsAboveTopOfCircle(document) == 0)
    #expect(try redPixels(document, rows: 0..<Self.size, columns: 0..<Self.size) == 0)
  }

  // MARK: - Documents and commands

  /// A start angle whose string, on a ring round the origin, lands inside the frame: a centre
  /// resolved as 0 instead of NaN would draw there.
  private static let angleInFrameFromTheOrigin: Float = 45

  /// The name `sessionWithANamedRadius` declares its radius under.
  private static let radiusName = "radius"
  /// Colour components come back as CGFloat from an 8-bit alpha, so they agree to this.
  private nonisolated static let alphaTolerance: CGFloat = 1e-3
  /// An ARGB colour's alpha byte sits in its top eight bits.
  private nonisolated static let argbAlphaShift: UInt32 = 24
  private nonisolated static let byteMaximum: CGFloat = 255

  /// The default label with every geometry field read from a float constant of the same value.
  private static func everyGeometryFieldAsAVariable() -> Data {
    Documents.textOnCircle(
      radius: .variable(radiusID), warp: .variable(warpID), center: .variable(centerID),
      startAngle: .variable(angleID),
      definitions: [
        (centerID, center), (radiusID, radius - Documents.textOnCircleWarp),
        (angleID, Documents.textOnCircleStartAngle), (warpID, Documents.textOnCircleWarp),
      ])
  }

  /// The default label with its radius a named float a host can write.
  private static func sessionWithANamedRadius() throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: Documents.textOnCircle(
        radius: .variable(radiusID),
        definitions: [(radiusID, radius - Documents.textOnCircleWarp)],
        names: [(radiusID, radiusName)]))
  }

  /// A document whose circle cannot be drawn, and why.
  struct DocumentWhoseCircleCannotBeDrawn: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let wireBytes: Data

    /// The centre is a variable the document never writes.
    static let centreNeverWritten = Self(
      testDescription: "centre never written",
      wireBytes: Documents.textOnCircle(center: .variable(centerID)))
    /// The radius and its warp are both 0.
    static let zeroRadius = Self(
      testDescription: "zero radius",
      wireBytes: Documents.textOnCircle(radius: .literal(0), warp: .literal(0)))
    /// An operator word where a number belongs reads no written value, as in Kotlin. The radius
    /// is a variable so the command resolves per frame rather than as literals.
    static let operatorWordAsCentre = Self(
      testDescription: "operator word as centre",
      wireBytes: Documents.textOnCircle(
        radius: .variable(radiusID),
        center: .raw(NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.add)),
        definitions: [(radiusID, radius - Documents.textOnCircleWarp)]))
  }

  /// Every document whose circle cannot be drawn that the suite checks.
  nonisolated static let documentsWhoseCircleCannotBeDrawn: [DocumentWhoseCircleCannotBeDrawn] = [
    .centreNeverWritten, .zeroRadius, .operatorWordAsCentre,
  ]

  /// The source's string, colour, text size (side / 6), start angle (270°, the top) and warp (0).
  private nonisolated static let androidXText = "WWWWW"
  private nonisolated static let androidXRed = Int(Int32(bitPattern: 0xffff_0000))
  private nonisolated static let androidXStartAngle: Float = 270
  /// The source's red test: red channel above 150, green and blue below 100.
  private nonisolated static let androidXRedMinimum: UInt8 = 150
  private nonisolated static let androidXOtherChannelMaximum: UInt8 = 100
  /// The source's `isGreaterThan(20)`: some of the string, not a stray pixel, drew in the band.
  private nonisolated static let androidXMinimumRedPixels = 20

  /// A canvas size the AndroidX geometry expressions read.
  enum CanvasSide { case width, height }
  /// The float ids `canvasSize` binds the canvas's width and height to, and its expressions'.
  private nonisolated static let canvasWidthID = 60
  private nonisolated static let canvasHeightID = 61
  private nonisolated static let firstExpressionID = 70

  /// `side operation operand` as AndroidX writes `width / 2f.rf`: a float expression the
  /// document defines, referenced by a word. Collected by `androidXTextOnCircle`.
  private static func canvasSideExpression(_ side: CanvasSide, _ operation: Int, _ operand: Float)
    -> GeometryField
  {
    let sideID = side == .width ? canvasWidthID : canvasHeightID
    return .expression(
      words: [
        .variable(sideID), .literal(operand),
        .raw(NativeSwiftFloatExpression.operatorWord(operation)),
      ])
  }

  /// A geometry field: a literal, or a float expression over the canvas size.
  enum GeometryField {
    case literal(Float)
    case expression(words: [NativeTestDocuments.FloatWord])
  }

  /// The source's `renderTextOnCircle`: "WWWWW" in red at side / 6 pt, outside the circle and
  /// centred on its top. Each expression field gets its own id from `firstExpressionID` on.
  private static func androidXTextOnCircle(
    center: GeometryField, centerY: GeometryField? = nil, radius: GeometryField
  ) -> Data {
    var expressions: [(id: Int, words: [Documents.FloatWord])] = []
    func word(_ field: GeometryField) -> Documents.FloatWord {
      switch field {
      case .literal(let literalValue): return .literal(literalValue)
      case .expression(let words):
        let expressionID = firstExpressionID + expressions.count
        expressions.append((expressionID, words))
        return .variable(expressionID)
      }
    }
    let centerXWord = word(center)
    let centerYWord = word(centerY ?? center)
    let radiusWord = word(radius)
    return Documents.textOnCircle(
      text: androidXText, textSize: Float(size) / 6,
      alignment: Alignment.center, placement: Placement.outside,
      radius: radiusWord, warp: .literal(0), center: centerXWord, centerY: centerYWord,
      startAngle: .literal(androidXStartAngle), labelColor: androidXRed,
      canvasSizeIDs: (canvasWidthID, canvasHeightID), expressions: expressions)
  }

  /// The `textOnCircle` commands of the session's frame at time 0, with no host wall clock.
  private static func circleCommands(in session: NativeSwiftDocumentSession) throws
    -> [NativeSwiftDrawCommandSnapshot]
  {
    drawCommands(in: try session.snapshot(wallClock: nil).root)
      .filter { $0.kind == NativeSwiftDrawKind.textOnCircle }
  }

  /// The circles `circleCommands(in:)` draws on.
  private static func circles(in session: NativeSwiftDocumentSession) throws
    -> [NativeSwiftTextOnCircle]
  {
    try circleCommands(in: session)
      .compactMap(NativeSwiftTextOnCircle.init(drawing:))
  }

  #if canImport(UIKit)
    /// A stroked `textOnCircle` command of the default label on the default circle.
    private static func strokedCircleCommand(colorARGB: UInt32, paintAlpha: Float)
      -> NativeDrawCommand
    {
      typealias ValueIndex = NativeSwiftTextOnCircle.ValueIndex
      var values = [Float](repeating: 0, count: ValueIndex.count)
      values[ValueIndex.centerX] = center
      values[ValueIndex.centerY] = center
      values[ValueIndex.radius] = radius
      values[ValueIndex.startAngle] = Documents.textOnCircleStartAngle
      return NativeDrawCommand(
        NativeSwiftDrawCommandSnapshot(
          kind: NativeSwiftDrawKind.textOnCircle, values: values, colorARGB: colorARGB,
          alpha: paintAlpha, strokeWidth: 1, isStroke: true, strokeCap: .butt,
          strokeJoin: .miter, blendMode: .sourceOver, path: [], pathWinding: .nonZero, image: nil,
          textureImageID: nil, textureTileModeX: 0, textureTileModeY: 0, shaderMatrix: nil,
          filterQuality: nil, usesComponentGeometry: false, gradient: nil,
          text: Documents.textOnCircleText, textSize: Documents.textOnCircleTextSize,
          textFlags: 0, unsetValueIndices: [], offscreenTarget: nil))
    }

    /// The attributes the canvas typesets `command`'s circle string with.
    private static func textAttributes(of command: NativeDrawCommand)
      -> [NSAttributedString.Key: Any]
    {
      NativeTextAttributes.circleString(
        for: command, font: .systemFont(ofSize: CGFloat(Documents.textOnCircleTextSize)),
        layoutDirection: .leftToRight
      ).attributes(at: 0, effectiveRange: nil)
    }

    /// Builds the host's frame of `document` under the default limits with `textBudget` text bytes,
    /// throwing as the host does when the frame does not fit.
    private func hostFrame(
      _ document: Data,
      textBudget: Int = RemoteComposeNativeExecutionLimits.default.maximumTextBytes
    ) throws {
      let session = try NativeSwiftDocumentSession.open(data: document)
      var limits = RemoteComposeNativeExecutionLimits.default
      limits.maximumTextBytes = textBudget
      _ = try NativeDocument(
        frame: .init(session: session, snapshot: try session.snapshot(), wallClock: nil),
        timeSeconds: 0, limits: limits)
    }
  #elseif canImport(AppKit)
    /// Renders the host's frame of `data` under the AppKit policy, throwing as the host does when
    /// the frame does not fit.
    private func hostFrame(_ document: Data) throws {
      _ = try png(document)
    }
  #endif

  // MARK: - Rendering and ink

  /// Every draw command of `node` and its descendants, depth first.
  private static func drawCommands(in node: NativeSwiftNodeSnapshot)
    -> [NativeSwiftDrawCommandSnapshot]
  {
    node.commands + node.children.flatMap(drawCommands)
  }

  /// Where the dark pixels of one frame are, relative to the circle's centre.
  struct Ink {
    /// The distance from the centre and the angle in degrees, 0..<360, of each dark pixel.
    let pixels: [(distance: Float, degrees: Double)]

    /// Dark pixels at a distance from the centre that `accept` takes.
    func count(where accept: (Float) -> Bool) -> Int { pixels.count { accept($0.distance) } }

    /// Dark pixels within `nearRingPoints` of the ring's own radius.
    var pixelsOnRing: Int {
      typealias Tests = NativeTextOnCircleRenderTests
      return count { abs($0 - Tests.radius) <= Tests.nearRingPoints }
    }

    /// Where the ink sits around the ring, as `ringBuckets` equal buckets.
    var ringSignature: [Bool] {
      let buckets = NativeTextOnCircleRenderTests.ringBuckets
      let bucketDegrees = 360 / Double(buckets)
      var signature = [Bool](repeating: false, count: buckets)
      for pixel in pixels {
        signature[min(max(Int(pixel.degrees / bucketDegrees), 0), buckets - 1)] = true
      }
      return signature
    }
  }

  /// The frame of `document` over white as RGBA bytes, rows top down. O(size²), once per test.
  private func rgbaPixels(_ document: Data) throws -> [UInt8] {
    let image = try #require(try frame(document))
    let size = Self.size
    var pixelBytes = [UInt8](repeating: 0, count: size * size * 4)
    // White first, so a transparent host frame and an opaque one read the same.
    try pixelBytes.withUnsafeMutableBytes { buffer in
      let context = try #require(
        CGContext(
          data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
          bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: size, height: size))
      context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    }
    return pixelBytes
  }

  /// Rec. 601 luma weights and the mid-grey ink threshold, as the Kotlin test's `isInk` uses them.
  private enum Luma {
    static let red = 0.299
    static let green = 0.587
    static let blue = 0.114
    static let inkThreshold = 128.0
  }

  private func render(_ document: Data) throws -> Ink {
    let size = Self.size
    let pixelBytes = try rgbaPixels(document)
    var pixels: [(Float, Double)] = []
    for y in 0..<size {
      for x in 0..<size {
        let offset = (y * size + x) * 4
        let luminance =
          Double(pixelBytes[offset]) * Luma.red + Double(pixelBytes[offset + 1]) * Luma.green
          + Double(pixelBytes[offset + 2]) * Luma.blue
        guard luminance < Luma.inkThreshold else { continue }
        // The bitmap's rows run top down, as the frame's do.
        let dx = Float(x) - Self.center
        let dy = Float(y) - Self.center
        let degrees = (atan2(Double(dy), Double(dx)) * Self.degreesPerRadian + 360)
          .truncatingRemainder(dividingBy: 360)
        pixels.append(((dx * dx + dy * dy).squareRoot(), degrees))
      }
    }
    return Ink(pixels: pixels)
  }

  /// The source's `redPixelsAboveTopOfCircle`: red pixels (red > 150, green and blue < 100) in the
  /// band between the top of the canvas and a quarter of its height, across its middle three
  /// fifths.
  private func redPixelsAboveTopOfCircle(_ document: Data) throws -> Int {
    let size = Self.size
    return try redPixels(document, rows: 0..<(size / 4), columns: (size / 5)..<(size * 4 / 5))
  }

  /// Pixels in `rows` × `columns` of `document`'s frame that pass the source's red test.
  private func redPixels(_ document: Data, rows: Range<Int>, columns: Range<Int>) throws -> Int {
    let size = Self.size
    let pixelBytes = try rgbaPixels(document)
    var redCount = 0
    for y in rows {
      for x in columns {
        let offset = (y * size + x) * 4
        let isRed =
          pixelBytes[offset] > Self.androidXRedMinimum
          && pixelBytes[offset + 1] < Self.androidXOtherChannelMaximum
          && pixelBytes[offset + 2] < Self.androidXOtherChannelMaximum
        if isRed {
          redCount += 1
        }
      }
    }
    return redCount
  }

  #if canImport(UIKit)
    private static let platform = "uikit"

    private func frame(_ document: Data) throws -> CGImage? {
      let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()
      let view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
      view.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = false
      format.preferredRange = .standard
      return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        view.layer.render(in: context.cgContext)
      }.cgImage
    }

    private func png(_ document: Data) throws -> Data {
      let image = try #require(try frame(document))
      return try #require(UIImage(cgImage: image).pngData())
    }
  #elseif canImport(AppKit)
    private static let platform = "appkit"

    private func frame(_ document: Data) throws -> CGImage? {
      let png = try png(document)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func png(_ document: Data) throws -> Data {
      try NativeAppKitWindowController.renderPNG(
        data: document, pixelWidth: Self.size, pixelHeight: Self.size, density: 1)
    }
  #endif
}
