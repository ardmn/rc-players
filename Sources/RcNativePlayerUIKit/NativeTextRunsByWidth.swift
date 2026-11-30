import Foundation

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// A label's long text in ``NativeTextRuns`` at the few widths its layout asks for; its owner
/// hears once per width when that size becomes exact, so a layout of several widths settles.
@MainActor final class NativeTextRunsByWidth {
  /// A Row measures a weighted text at the row's width and at its share, and a text whose lines
  /// never wrap is drawn at its own width: a layout pass asks for three widths.
  static let widthCapacity = 3

  /// How far a box may fall short of a text's height and still hold it: layout arithmetic
  /// (padding, scale) may hand back the measured height less a rounding error.
  static let heightTolerance: CGFloat = 0.5

  /// The widths whose exact sizes are kept; past them all are forgotten and learnt again.
  static let exactSizeLimit = 16

  /// The runs kept, the one used longest ago first.
  private(set) var keptRuns: [NativeTextRuns] = []
  /// Each width's size once its runs were laid out to the end.
  private var exactSizes: [CGFloat: CGSize] = [:]

  /// How long new runs may be laid out on the main actor before the rest moves to the background.
  var layoutBudget = NativeTextRunsLayoutBudget.halfFrame
  /// Called after runs are added to `runs`, with the band of the text they cover.
  var onRunsAdded: ((_ runs: NativeTextRuns, _ band: ClosedRange<CGFloat>) -> Void)?
  /// Called the first time a width's size becomes exact, so the owner lays out again.
  var onSizeSettled: (() -> Void)?

  /// What decides whether a box shows every line of a long text.
  struct Request {
    /// The text's UTF-16 length.
    let length: Int
    /// The length a text must pass before it is laid out in runs.
    let longTextLength: Int
    /// The label's line cap, 0 for none.
    let maximumLines: Int
    /// Whether the label fits its font to the box: Kotlin's `RcBasicText` never lays such a text
    /// out in runs.
    let isAutosized: Bool
    /// Whether the text is cut at the box's height rather than drawn past it.
    let clipsHeight: Bool
  }

  /// The runs of a long text that a `box` shows every line of, nil for a text the box may cut or
  /// that is short. A box of finite height shows every line when it holds the text's height,
  /// as the box a scroll places the text in after measuring it unbounded does.
  ///
  /// - Parameter text: the whole text, built only when new runs are laid out.
  func runsShowingEveryLine(
    _ request: Request, in box: CGSize, text: () -> NSAttributedString
  ) -> NativeTextRuns? {
    let mayShowEveryLine =
      request.length > request.longTextLength && request.maximumLines == 0
      && !request.isAutosized && box.width.isFinite && box.width > 0
    guard mayShowEveryLine else { return nil }
    if request.clipsHeight, box.height.isFinite {
      guard let height = knownHeight(atWidth: box.width),
        box.height + Self.heightTolerance >= height
      else { return nil }
    }
    return runs(atWidth: box.width) ?? laidOutRuns(of: text(), width: box.width)
  }

  /// The size `runs` take: the exact size of their width once known, so runs laid out again at
  /// that width report it from the start.
  func size(of runs: NativeTextRuns) -> CGSize {
    exactSizes[runs.width] ?? runs.size
  }

  /// `size(of:)` no taller than `box`, which may fall `heightTolerance` short of the text.
  func size(of runs: NativeTextRuns, in box: CGSize) -> CGSize {
    let size = size(of: runs)
    return CGSize(width: size.width, height: min(size.height, box.height))
  }

  /// Forgets every run and size, for a new text, font, colour or alignment.
  func discardAll() {
    keptRuns.forEach { $0.cancel() }
    keptRuns.removeAll()
    exactSizes.removeAll()
  }

  /// The kept runs at `width`, now the most recently used.
  private func runs(atWidth width: CGFloat) -> NativeTextRuns? {
    guard let index = keptRuns.firstIndex(where: { $0.width == width }) else { return nil }

    let runs = keptRuns.remove(at: index)
    keptRuns.append(runs)
    return runs
  }

  /// The height the text takes at `width`, in whole points, if runs at that width are kept, or
  /// runs at another width whose lines all fit in `width` unwrapped and so break the same.
  private func knownHeight(atWidth width: CGFloat) -> CGFloat? {
    let sameLines =
      keptRuns.first { $0.width == width }
      ?? keptRuns.last { runs in
        !runs.wraps && runs.widestLine.rounded(.up) <= width
      }
    return sameLines.map { size(of: $0).height }
  }

  private func laidOutRuns(of text: NSAttributedString, width: CGFloat) -> NativeTextRuns {
    if keptRuns.count >= Self.widthCapacity {
      keptRuns.removeFirst().cancel()
    }
    let runs = NativeTextRuns(text: text, width: width, budget: layoutBudget)
    runs.onRunsAdded = { [weak self, weak runs] band in
      guard let self, let runs else { return }
      self.onRunsAdded?(runs, band)
    }
    runs.onComplete = { [weak self, weak runs] in
      guard let self, let runs else { return }
      self.settle(runs)
    }
    if runs.heightStrategy == .exact {
      keepExactSize(of: runs)
    }
    keptRuns.append(runs)
    return runs
  }

  /// Keeps the exact size of `runs`' width, and tells the owner if it was not known.
  private func settle(_ runs: NativeTextRuns) {
    if keepExactSize(of: runs) {
      onSizeSettled?()
    }
  }

  /// Keeps the exact size of `runs`' width; returns whether it was not known.
  @discardableResult private func keepExactSize(of runs: NativeTextRuns) -> Bool {
    guard exactSizes[runs.width] == nil else { return false }
    if exactSizes.count >= Self.exactSizeLimit {
      exactSizes.removeAll(keepingCapacity: true)
    }
    exactSizes[runs.width] = runs.size
    return true
  }
}
