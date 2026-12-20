import CoreGraphics
import CoreText
import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// Draws a typeset line along a `DrawTextOnCircle`'s circle, on the UIKit and AppKit canvases.
///
/// Each host typesets the string itself; `NativeSwiftTextOnCircle.glyphs(advances:)` places it.
enum NativeTextOnCircle {
  /// One glyph of a typeset line: its run, its index in the run, its x on the line, its advance.
  struct LineGlyph {
    let run: CTRun
    let index: CFIndex
    let lineX: CGFloat
    let advance: CGFloat
  }

  /// A string typeset once: its line, its glyphs in visual order, and their advances as the core
  /// takes them.
  struct TypesetString {
    let line: CTLine
    let glyphs: [LineGlyph]
    let advances: [Float]

    /// Typesets `string` with shaped advances, kerning included, as Android's
    /// `Paint.measureText` measures them. O(n) in the glyphs.
    init(_ string: NSAttributedString) {
      line = CTLineCreateWithAttributedString(string)
      var glyphs: [LineGlyph] = []
      for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { continue }
        var positions = [CGPoint](repeating: .zero, count: count)
        var advances = [CGSize](repeating: .zero, count: count)
        CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
        CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)
        for index in 0..<count {
          glyphs.append(
            LineGlyph(
              run: run, index: index, lineX: positions[index].x, advance: advances[index].width))
        }
      }
      self.glyphs = glyphs
      advances = glyphs.map { Float($0.advance) }
    }
  }

  /// A canvas's typeset circle strings, keyed by the whole attributed string so any attribute change
  /// retypesets; one not drawn for a whole pass is dropped. Main-actor isolated, as its canvas.
  @MainActor final class TypesetStringCache {
    private var drawnThisPass: [NSAttributedString: TypesetString] = [:]
    private var drawnLastPass: [NSAttributedString: TypesetString] = [:]
    /// How many strings were typeset rather than reused, for tests and measurement.
    private(set) var typesetCount = 0

    /// Starts a draw pass: strings the previous pass drew stay available to this one.
    func beginPass() {
      drawnLastPass = drawnThisPass
      drawnThisPass = [:]
    }

    /// `string` typeset, reused from this or the last pass when an equal string was typeset there.
    func typeset(_ string: NSAttributedString) -> TypesetString {
      let reused = drawnThisPass[string] ?? drawnLastPass[string]
      if reused == nil { typesetCount += 1 }
      let typeset = reused ?? TypesetString(string)
      drawnThisPass[string] = typeset
      return typeset
    }
  }

  /// The `.strokeWidth` attribute that outlines text with a `strokeWidth`-point pen: a percentage
  /// of the point size, positive for outline only, and never 0, which would fill instead.
  static func outlineStrokeWidth(strokeWidth: CGFloat, pointSize: CGFloat) -> CGFloat {
    max(strokeWidth / pointSize * percent, minimumOutlinePercent)
  }
  private static let percent: CGFloat = 100
  private static let minimumOutlinePercent: CGFloat = 0.1

  /// Draws a typeset string's glyphs along a circle, each centred on its place with its baseline
  /// on the arc. O(n) in the glyphs.
  ///
  /// - Parameters:
  ///   - string: The typeset string, drawn in its visual order.
  ///   - circle: The circle the core resolved.
  ///   - context: A y-down context.
  static func draw(
    _ string: TypesetString, along circle: NativeSwiftTextOnCircle, in context: CGContext
  ) {
    let placements = circle.glyphs(advances: string.advances)
    for (glyph, placement) in zip(string.glyphs, placements) {
      context.saveGState()
      context.translateBy(x: CGFloat(placement.x), y: CGFloat(placement.y))
      context.rotate(by: CGFloat(placement.rotationRadians))
      // CoreText draws y-up: flip so the glyph stands on the arc.
      context.scaleBy(x: 1, y: -1)
      context.textMatrix = .identity
      // The run draws at its line x: shift so the glyph's centre is on the origin.
      context.textPosition = CGPoint(x: -(glyph.lineX + glyph.advance / 2), y: 0)
      CTRunDraw(glyph.run, context, CFRange(location: glyph.index, length: 1))
      context.restoreGState()
    }
  }
}

extension NativeSwiftDrawCommandSnapshot {
  /// Whether the command typesets its string itself: a circle's or a path's.
  private var typesetsItsString: Bool {
    kind == NativeSwiftDrawKind.textOnCircle || kind == NativeSwiftDrawKind.textOnPath
  }

  /// The circle's or path's string, which spends the frame's text budget as a text component's
  /// string does, even on a frame whose circle cannot be drawn and draws nothing. Empty for every
  /// other kind.
  var typesetStrings: [String?] { typesetsItsString ? [text] : [] }

  /// The circle's or path's text size, which must be finite as a text component's is. Empty for
  /// every other kind.
  var typesetTextSizes: [Float] { typesetsItsString ? [textSize] : [] }
}

#if canImport(UIKit)
  import UIKit

  extension NativeTextAttributes {
    /// A canvas `DrawTextOnCircle`'s string. It keeps the colour's own alpha: the canvas has
    /// already put the paint alpha on the context.
    static func circleString(
      for command: NativeDrawCommand, font: UIFont, layoutDirection: UIUserInterfaceLayoutDirection
    ) -> NSAttributedString {
      string(
        for: command, font: font, scale: 1, layoutDirection: layoutDirection,
        keepingColorAlpha: true)
    }
  }
#endif
