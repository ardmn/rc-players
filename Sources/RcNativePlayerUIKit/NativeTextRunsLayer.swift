import Foundation
import QuartzCore

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// Draws a long text's ``NativeTextRun``s in tiles as wide as the text, so only the tiles on screen
/// are drawn however tall the text is; a tile lays out each run it draws on its own thread.
final class NativeTextRunsLayer: CATiledLayer, @unchecked Sendable {
  private let lock = NSLock()
  /// The runs to draw, the width they were laid out at and their tallest line, guarded by `lock`.
  private var lockedRuns: (runs: [NativeTextRun], width: CGFloat, overhang: CGFloat) = (
    runs: [], width: 0, overhang: 0
  )

  override class func fadeDuration() -> CFTimeInterval { 0 }

  /// A new display scale resizes the tiles, which are counted in pixels.
  override var contentsScale: CGFloat {
    didSet {
      guard contentsScale != oldValue else { return }
      lock.lock()
      let runs = lockedRuns.runs
      lock.unlock()
      resizeTiles(for: runs)
    }
  }

  /// The tallest tile, in points: a taller one keeps more pixels than the layouts it saves cost.
  static let maximumTileHeight: CGFloat = 1_024

  /// Draws `runs`, laid out at `width`, redrawing only the tiles in `changedBand` when given.
  func show(_ runs: [NativeTextRun], width: CGFloat, changedBand: ClosedRange<CGFloat>? = nil) {
    let overhang = runs.map(\.tallestLine).max() ?? 0
    lock.lock()
    lockedRuns = (runs: runs, width: width, overhang: overhang)
    lock.unlock()
    resizeTiles(for: runs)
    guard let changedBand else {
      setNeedsDisplay()
      return
    }
    // The new runs' ink may hang into the tiles around them.
    setNeedsDisplay(
      CGRect(
        x: bounds.minX, y: changedBand.lowerBound - overhang, width: bounds.width,
        height: changedBand.upperBound - changedBand.lowerBound + 2 * overhang))
  }

  private func resizeTiles(for runs: [NativeTextRun]) {
    let tileSize = Self.tileSize(width: bounds.width, runs: runs, scale: contentsScale)
    if self.tileSize != tileSize { self.tileSize = tileSize }
  }

  /// Tiles, in pixels, as wide as the layer and as tall as its first run, so a screen lays each
  /// run out about twice rather than once per default 256-pixel tile it crosses.
  static func tileSize(width: CGFloat, runs: [NativeTextRun], scale: CGFloat) -> CGSize {
    let runHeight = runs.first.map { $0.bottom - $0.top } ?? maximumTileHeight
    let height = min(max(runHeight, 1), maximumTileHeight)
    return CGSize(
      width: (max(width, 1) * scale).rounded(.up), height: (height * scale).rounded(.up))
  }

  override func draw(in context: CGContext) {
    lock.lock()
    let shown = lockedRuns
    lock.unlock()
    #if !canImport(UIKit)
      // An AppKit layer not under a flipped view draws bottom up; the runs stand top down.
      if !contentsAreFlipped() {
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
      }
    #endif
    let tile = context.boundingBoxOfClipPath
    let drawn = Self.runs(
      shown.runs, inkingBand: tile.minY...tile.maxY, overhang: shown.overhang)
    guard !drawn.isEmpty else { return }

    #if canImport(UIKit)
      UIGraphicsPushContext(context)
      for run in drawn { NativeTextRunStack.draw(run, width: shown.width) }
      UIGraphicsPopContext()
    #else
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      for run in drawn { NativeTextRunStack.draw(run, width: shown.width) }
      NSGraphicsContext.restoreGraphicsState()
    #endif
  }

  /// The runs whose ink may reach into `band`: those it crosses, and their neighbours up to
  /// `overhang` away, whose accents and descenders overhang their lines. Runs are in text
  /// order, so the first is found by binary search.
  static func runs(
    _ runs: [NativeTextRun], inkingBand band: ClosedRange<CGFloat>, overhang: CGFloat
  ) -> ArraySlice<NativeTextRun> {
    var low = 0
    var high = runs.count
    while low < high {
      let middle = (low + high) / 2
      if runs[middle].bottom + overhang < band.lowerBound {
        low = middle + 1
      } else {
        high = middle
      }
    }
    let end = runs[low...].firstIndex { $0.top - overhang > band.upperBound } ?? runs.count
    return runs[low..<end]
  }
}
