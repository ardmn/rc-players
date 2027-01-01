/// Where each element of a component's modifier chain sits in its layout box under measure version
/// 5, which is where a press handler written at that point of the chain answers.
///
/// The chain is a stack of elements: element `j` is modifier `j` wrapped around element `j + 1`,
/// and the last is the component's content box. Each modifier sizes itself within the constraints
/// it received and places what it wraps inside it, as `CompositionalMeasurePolicy`'s backward pass
/// (and Compose UI's `LayoutModifier`s) do:
///
/// - a padding places it at its left and top insets;
/// - a size or constraint (`width`, `widthIn`, `requiredWidth`, ...) reports its size coerced into
///   the constraints it received and centres what it holds in that, so a required size larger than
///   its parent allows overhangs it on both sides, and one smaller sits in its middle;
/// - a scroll places it at its start, and clips it: what lies inside a scroll is pressable only
///   within the scroll's viewport, as its content is drawn only there.
///
/// Lengths are in the layout's units, relative to the top left of the component's layout box,
/// before any offset modifier moves it.
public struct NativeSwiftChainFrames: Sendable, Equatable {
  public struct Rect: Sendable, Equatable {
    public var x: Float
    public var y: Float
    public var width: Float
    public var height: Float

    public init(x: Float, y: Float, width: Float, height: Float) {
      self.x = x
      self.y = y
      self.width = width
      self.height = height
    }
  }

  /// What one modifier of the chain does to the element it wraps.
  public enum Link: Sendable, Equatable {
    case padding(left: Float, top: Float, right: Float, bottom: Float)
    /// A size, fill, intrinsic size or constraint modifier, required or not.
    case dimension
    case scroll
  }

  /// One modifier and the constraints it received, in chain order. A maximum at or past half of
  /// `Float.greatestFiniteMagnitude` is unbounded.
  public struct Step: Sendable, Equatable {
    public var link: Link
    public var minWidth: Float
    public var maxWidth: Float
    public var minHeight: Float
    public var maxHeight: Float

    public init(link: Link, minWidth: Float, maxWidth: Float, minHeight: Float, maxHeight: Float) {
      self.link = link
      self.minWidth = minWidth
      self.maxWidth = maxWidth
      self.minHeight = minHeight
      self.maxHeight = maxHeight
    }
  }

  /// `frames[j]` is element `j`; the last is the content box. One more than the chain's modifiers.
  public let frames: [Rect]
  /// The chain positions of its scroll modifiers. Element `j` is cut to the viewport, `frames[k]`,
  /// of every scroll `k` before it.
  public let scrollPositions: [Int]

  /// The frames of a chain whose content box measured `contentWidth` by `contentHeight`.
  public init(steps: [Step], contentWidth: Float, contentHeight: Float) {
    var width = contentWidth
    var height = contentHeight
    var sizes = [(width: Float, height: Float)](
      repeating: (0, 0), count: steps.count + 1)
    // Where element `j + 1` sits in element `j`.
    var placements = [(x: Float, y: Float)](repeating: (0, 0), count: steps.count)
    sizes[steps.count] = (width, height)
    for index in stride(from: steps.count - 1, through: 0, by: -1) {
      let step = steps[index]
      switch step.link {
      case .padding(let left, let top, let right, let bottom):
        placements[index] = (left, top)
        width = Self.clampAxis(step.minWidth, step.maxWidth, width + left + right)
        height = Self.clampAxis(step.minHeight, step.maxHeight, height + top + bottom)
      case .dimension:
        let visibleWidth = Self.clampAxis(step.minWidth, step.maxWidth, width)
        let visibleHeight = Self.clampAxis(step.minHeight, step.maxHeight, height)
        placements[index] = ((visibleWidth - width) * 0.5, (visibleHeight - height) * 0.5)
        width = visibleWidth
        height = visibleHeight
      case .scroll:
        width = Self.clampAxis(step.minWidth, step.maxWidth, width)
        height = Self.clampAxis(step.minHeight, step.maxHeight, height)
      }
      sizes[index] = (width, height)
    }
    var frames: [Rect] = []
    frames.reserveCapacity(sizes.count)
    var x: Float = 0
    var y: Float = 0
    for (index, size) in sizes.enumerated() {
      frames.append(Rect(x: x, y: y, width: size.width, height: size.height))
      if index < placements.count {
        x += placements[index].x
        y += placements[index].y
      }
    }
    self.frames = frames
    scrollPositions = steps.indices.filter { steps[$0].link == .scroll }
  }

  /// The viewports of the scrolls that hold element `position`, outermost first.
  public func viewports(at position: Int) -> [Rect] {
    scrollPositions.filter { $0 < position }.compactMap { frame(at: $0) }
  }

  /// The element at `position` modifiers into the chain, if the chain has that many.
  public func frame(at position: Int) -> Rect? {
    frames.indices.contains(position) ? frames[position] : nil
  }

  static let unboundedThreshold = Float.greatestFiniteMagnitude * 0.5

  /// `clampAxis`, as the layout coerces each modifier's size.
  static func clampAxis(_ minimum: Float, _ maximum: Float, _ value: Float) -> Float {
    let bounded = value > minimum ? value : minimum
    if maximum < unboundedThreshold { return bounded > maximum ? maximum : bounded }
    return bounded <= Float.greatestFiniteMagnitude ? bounded : minimum
  }
}
