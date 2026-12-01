import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// What a non-finite value stops drawing (`NativeCanvasCommands.drawable`), as AndroidX's Skia
/// canvas stops it; the UIKit and AppKit renderers share it.
@Suite struct NativeCanvasCommandsTests {
  typealias Kind = NativeSwiftDrawKind
  typealias Draws = NativeTestDrawCommands
  typealias Command = NativeSwiftDrawCommandSnapshot

  /// A command a renderer is left to draw, named by what it does; a marker by its tag.
  enum Drawn: Equatable {
    case save
    case restore
    case rotate
    case scale
    /// A translate, skew or matrix.
    case otherTransform
    case redirect
    case marker(Int)
    case other(kind: Int)
  }

  /// The commands `NativeCanvasCommands.drawable` leaves of `commands`, as ``Drawn`` values.
  static func drawn(_ commands: [Command]) -> [Drawn] {
    NativeCanvasCommands.drawable(commands).map { command in
      switch command.kind {
      case Kind.matrixSave: .save
      case Kind.matrixRestore: .restore
      case Kind.matrixRotate: .rotate
      case Kind.matrixScale: .scale
      case Kind.matrixTranslate, Kind.matrixSkew, Kind.matrixFromPath: .otherTransform
      case Kind.drawToBitmap: .redirect
      case Kind.rect: .marker(Int(command.values[0]))
      default: .other(kind: command.kind)
      }
    }
  }

  static let save = Draws.command(Kind.matrixSave)
  static let restore = Draws.command(Kind.matrixRestore)

  /// The side of a ``marker(_:)``; any finite size draws.
  static let markerSide: Float = 5

  /// A small rect whose left edge is `tag`, so the draws left can be told apart.
  static func marker(_ tag: Int) -> Command {
    let left = Float(tag)
    return Draws.rect(left, 0, left + markerSide, markerSide)
  }

  static func translate(dx: Float, dy: Float) -> Command {
    Draws.command(Kind.matrixTranslate, [dx, dy])
  }

  static func scale(x: Float, y: Float, pivotX: Float, pivotY: Float) -> Command {
    Draws.command(Kind.matrixScale, [x, y, pivotX, pivotY])
  }

  static func rotate(degrees: Float, pivotX: Float, pivotY: Float) -> Command {
    Draws.command(Kind.matrixRotate, [degrees, pivotX, pivotY])
  }

  static func skew(x: Float, y: Float) -> Command {
    Draws.command(Kind.matrixSkew, [x, y])
  }

  /// A `MatrixFromPath` whose six values are `matrix`'s, in `CGAffineTransform`'s order.
  static func matrix(_ matrix: CGAffineTransform) -> Command {
    let values = [matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty].map { Float($0) }
    return Draws.command(Kind.matrixFromPath, values)
  }

  static func clipRect(_ left: Float, _ top: Float, _ right: Float, _ bottom: Float) -> Command {
    Draws.command(Kind.clipRect, [left, top, right, bottom])
  }

  /// A `ClipPath` of a one-point path at `point`, combined by region operation `regionOp`.
  static func clipPath(regionOp: Float, point: [Float]) -> Command {
    Draws.command(Kind.clipPath, [regionOp], path: point)
  }

  /// Each matrix command with a non-finite operand; a NaN pivot x is no operand.
  static let transformsWithANonFiniteOperand: [Command] = [
    translate(dx: .nan, dy: 0), translate(dx: 0, dy: .infinity),
    scale(x: .nan, y: 1, pivotX: .nan, pivotY: .nan), scale(x: 1, y: 1, pivotX: 5, pivotY: .nan),
    rotate(degrees: .infinity, pivotX: .nan, pivotY: .nan),
    rotate(degrees: 45, pivotX: -.infinity, pivotY: 0), skew(x: .nan, y: 0),
    matrix(CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: .nan, ty: 0)),
  ]

  /// Skia rejects every draw under a non-finite matrix (`SkCanvas::quickReject`) until the restore
  /// that pops it; a nested scope inherits it, and the scope outside it draws again.
  @Test(arguments: transformsWithANonFiniteOperand)
  func aNonFiniteTransformDrawsNothingUntilItsRestore(_ transform: Command) {
    let commands = [
      Self.save, transform, Self.marker(1), Self.save, Self.marker(2), Self.restore,
      Self.marker(3), Self.restore, Self.marker(4),
    ]

    let drawn = Self.drawn(commands)

    #expect(drawn == [.save, .save, .restore, .restore, .marker(4)], "\(transform.values)")
  }

  /// Without a save the node's own scope draws nothing more; a stray restore does not end it.
  @Test func aNonFiniteTransformOutsideASaveSuppressesTheRestOfTheNode() {
    let commands = [
      Self.marker(1), Self.translate(dx: .nan, dy: .nan), Self.restore, Self.marker(2),
    ]

    let drawn = Self.drawn(commands)

    #expect(drawn == [.marker(1), .restore])
  }

  /// A NaN pivot x is AndroidX's "no pivot" (`AndroidPaintContext.matrixRotate`, `matrixScale`):
  /// the transform applies, and its pivot y is ignored with it.
  @Test func aNaNPivotIsNoPivot() {
    let rotate = Self.rotate(degrees: 45, pivotX: .nan, pivotY: .infinity)
    let scale = Self.scale(x: 2, y: 3, pivotX: .nan, pivotY: .nan)

    let drawn = Self.drawn([rotate, scale, Self.marker(1)])

    #expect(drawn == [.rotate, .scale, .marker(1)])
  }

  /// `SkCanvas::clipRect` returns without clipping for a non-finite rectangle.
  @Test func aNonFiniteClipRectIsIgnored() {
    let clip = Self.clipRect(0, .nan, Self.markerSide, Self.markerSide)

    let drawn = Self.drawn([Self.save, clip, Self.marker(1), Self.restore])

    #expect(drawn == [.save, .marker(1), .restore])
  }

  /// `SkRegion::setPath` reads a non-finite path as empty, so intersecting with it clips the
  /// scope away until its restore.
  @Test func aNonFiniteIntersectingClipPathClipsItsScopeAway() {
    let intersect = Float(NativeSwiftClipRegionOp.intersect)
    let clip = Self.clipPath(regionOp: intersect, point: [0, .nan])

    let drawn = Self.drawn([Self.save, clip, Self.marker(1), Self.restore, Self.marker(2)])

    #expect(drawn == [.save, .restore, .marker(2)])
  }

  /// Cutting an empty region (`SkRegion::setPath` of a non-finite path) out changes nothing.
  @Test func aNonFiniteDifferenceClipPathIsIgnored() {
    let difference = Float(NativeSwiftClipRegionOp.difference)
    let clip = Self.clipPath(regionOp: difference, point: [.infinity, 0])

    let drawn = Self.drawn([clip, Self.marker(1)])

    #expect(drawn == [.marker(1)])
  }

  /// The renderers read the region operation as an integer, so a NaN one is no clip at all.
  @Test func aClipPathWithoutAnIntegerRegionOperationIsIgnored() {
    let clip = Self.clipPath(regionOp: .nan, point: [0, 0])

    let drawn = Self.drawn([clip, Self.marker(1)])

    #expect(drawn == [.marker(1)])
  }

  /// Saves and restores pair up whatever their paint, so the scopes after them stay balanced.
  @Test func aSaveAndRestoreAreKeptWhateverTheirPaint() {
    let save = Draws.command(Kind.matrixSave, alpha: .nan)
    let restore = Draws.command(Kind.matrixRestore, alpha: .infinity)

    let drawn = Self.drawn([save, Self.marker(1), restore])

    #expect(drawn == [.save, .marker(1), .restore])
  }

  /// A non-finite draw is dropped by itself and stops nothing after it.
  @Test func aNonFiniteDrawIsDroppedOnItsOwn() {
    let rectWithANaNTop = Draws.rect(0, .nan, 5, 5)

    let drawn = Self.drawn([rectWithANaNTop, Self.marker(1)])

    #expect(drawn == [.marker(1)])
  }

  /// A `DrawToBitmap` draws into another canvas (`AndroidPaintContext.drawToBitmap` swaps
  /// `mCanvas`), whose matrix the earlier transform did not touch.
  @Test func aDrawToBitmapEndsTheSuppression() {
    let bitmapID = 5
    let commands = [
      Self.translate(dx: .nan, dy: 0), Self.marker(1), Draws.redirect(toBitmap: bitmapID),
      Self.marker(2),
    ]

    let drawn = Self.drawn(commands)

    #expect(drawn == [.redirect, .marker(2)])
  }

  /// Each canvas keeps its own matrix, as AndroidX returns to `mMainCanvas` or the bitmap's cached
  /// `Canvas` (`mCCache`), so a suppression holds again when drawing returns to its canvas.
  @Test func returningToACanvasRestoresItsSuppression() {
    let suppressed = 5
    let fresh = 6
    let main = NativeSwiftDrawToBitmapID.mainCanvas
    let nonFinite = Self.translate(dx: .nan, dy: 0)
    let commands = [
      nonFinite, Self.marker(1), Draws.redirect(toBitmap: suppressed), Self.marker(2), nonFinite,
      Self.marker(3), Draws.redirect(toBitmap: main), Self.marker(4),
      Draws.redirect(toBitmap: fresh), Self.marker(5), Draws.redirect(toBitmap: suppressed),
      Self.marker(6),
    ]

    let drawn = Self.drawn(commands)

    #expect(drawn == [.redirect, .marker(2), .redirect, .redirect, .marker(5), .redirect])
  }

  // MARK: - Draw values on UIKit

  /// The coordinate limit the draw-value tests hold coordinates to.
  static let coordinateLimit: Float = 10
  /// A hundred times ``coordinateLimit``: a coordinate this far is clamped, an angle is not.
  static let farPastTheLimit: Float = 1_000

  static let limits = RemoteComposeNativeExecutionLimits(
    maximumCoordinateMagnitude: Double(coordinateLimit))

  /// A transform's operands are not coordinates: clamping a scale or an angle changes the drawing,
  /// and a spinner's angle grows past any coordinate limit (46 minutes at 360°/s past 1,000,000).
  @Test(arguments: [
    translate(dx: farPastTheLimit, dy: -farPastTheLimit),
    scale(x: farPastTheLimit, y: -farPastTheLimit, pivotX: 2 * coordinateLimit, pivotY: 0),
    rotate(degrees: farPastTheLimit, pivotX: farPastTheLimit, pivotY: 0),
    matrix(
      CGAffineTransform(
        a: CGFloat(farPastTheLimit), b: 0, c: 0, d: 1, tx: CGFloat(farPastTheLimit), ty: 0)),
  ])
  func aTransformsOperandsAreNotClamped(_ transform: Command) {
    let drawValues = Self.limits.drawValues(of: transform)

    #expect(drawValues == transform.values.map { CGFloat($0) })
  }

  /// A rotate's NaN pivot reaches the renderer as NaN, which it reads as "no pivot".
  @Test func aNaNRotatePivotIsKept() {
    let rotate = Self.rotate(degrees: 45, pivotX: .nan, pivotY: 0)

    let drawValues = Self.limits.drawValues(of: rotate)

    #expect(drawValues[1].isNaN)
  }

  /// An arc's oval is coordinates, clamped to the limit; its start and sweep angles are not.
  @Test func anArcsOvalIsClampedButNotItsAngles() {
    let far = Self.farPastTheLimit
    let limit = CGFloat(Self.coordinateLimit)
    let arc = Draws.command(Kind.arc, [-far, 0, far, 5, far, far])

    let drawValues = Self.limits.drawValues(of: arc)

    #expect(drawValues == [-limit, 0, limit, 5, CGFloat(far), CGFloat(far)])
  }

  @Test func aRectsCoordinatesAreClampedToTheLimit() {
    let far = Self.farPastTheLimit
    let limit = CGFloat(Self.coordinateLimit)
    let rect = Draws.rect(-far, 0, far, 5)

    let drawValues = Self.limits.drawValues(of: rect)

    #expect(drawValues == [-limit, 0, limit, 5])
  }
}
