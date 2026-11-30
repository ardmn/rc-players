import Foundation
import QuartzCore

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// Draws a long text's ``NativeTextRun``s tile by tile, so only the tiles on screen are drawn,
/// however tall the text: a megabyte's lines stand hundreds of thousands of points high.
///
/// `CATiledLayer` draws its tiles on background threads, so the runs it draws are read under a
/// lock and each tile lays its runs out with a TextKit stack of its own.
final class NativeTextRunsLayer: CATiledLayer, @unchecked Sendable {
  private let lock = NSLock()
  /// The runs to draw, the width they were laid out at and their tallest line, guarded by `lock`.
  private var lockedRuns: (runs: [NativeTextRun], width: CGFloat, overhang: CGFloat) = (
    runs: [], width: 0, overhang: 0
  )

  override class func fadeDuration() -> CFTimeInterval { 0 }

  /// Draws `runs`, laid out at `width`, redrawing only the tiles in `changedBand` when given.
  func show(_ runs: [NativeTextRun], width: CGFloat, changedBand: ClosedRange<CGFloat>? = nil) {
    lock.lock()
    lockedRuns = (runs: runs, width: width, overhang: runs.map(\.tallestLine).max() ?? 0)
    lock.unlock()
    guard let changedBand else {
      setNeedsDisplay()
      return
    }
    setNeedsDisplay(
      CGRect(
        x: bounds.minX, y: changedBand.lowerBound, width: bounds.width,
        height: changedBand.upperBound - changedBand.lowerBound))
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
