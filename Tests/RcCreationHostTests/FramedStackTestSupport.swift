#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// The lengths of the framed-stack scenes, in points.
  enum FramedStackSize {
    static let redWidth = 40.0
    static let redHeight = 20.0
    static let greenWidth = 20.0
    static let greenHeight = 10.0
    static let spacing = 4.0
    /// Odd, so that half of the free room is not a whole point.
    static let frameWidth = 101.0
    static let frameHeight = 81.0
    /// Shorter than the red and green squares together.
    static let tightWidth = 40.0
    static let tightHeight = 20.0
    /// Shows what spills out of a tight frame.
    static let margin = 30.0
    /// The second frame around a framed stack.
    static let outerWidth = 151.0
    static let outerHeight = 111.0
    static let padding = 6.0
    static let cornerRadius = 2.0
  }

  /// The direction a stack puts its children in.
  enum StackDirection: CaseIterable {
    case horizontal, vertical

    /// `view` in a frame that is `width` wide for a row or `height` high for a column.
    @RemoteViewBuilder func remoteFrame(
      _ view: some RemoteView, width: RemoteFloat, height: RemoteFloat
    ) -> some RemoteView {
      switch self {
      case .horizontal: view.frame(width: width)
      case .vertical: view.frame(height: height)
      }
    }

    @ViewBuilder func swiftUIFrame(
      _ view: some View, width: Double, height: Double, alignment: Alignment = .center
    ) -> some View {
      switch self {
      case .horizontal: view.frame(width: width, alignment: alignment)
      case .vertical: view.frame(height: height, alignment: alignment)
      }
    }

    /// `view` in the usual frame, which leaves the children free room.
    func framed(_ view: some RemoteView) -> some RemoteView {
      remoteFrame(
        view, width: RemoteFloat(FramedStackSize.frameWidth),
        height: RemoteFloat(FramedStackSize.frameHeight))
    }

    @MainActor func framed(_ view: some View, alignment: Alignment = .center) -> some View {
      swiftUIFrame(
        view, width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight,
        alignment: alignment)
    }
  }

  /// The frame a stack is given.
  enum StackFrame: CaseIterable {
    case none, width, height, widthAndHeight, filledWidth, filledWidthAndHeight

    /// Whether the frame sets the stack's length across the direction of its children.
    func isSet(across direction: StackDirection) -> Bool {
      switch (self, direction) {
      case (.none, _), (.width, .horizontal), (.filledWidth, .horizontal), (.height, .vertical):
        false
      default: true
      }
    }

    /// Whether the frame gives the stack an exact length in the direction of its children.
    func isExact(along direction: StackDirection) -> Bool {
      switch (self, direction) {
      case (.width, .horizontal), (.widthAndHeight, _), (.height, .vertical),
        (.filledWidthAndHeight, .vertical):
        true
      default: false
      }
    }

    @RemoteViewBuilder func remote(_ stack: some RemoteView) -> some RemoteView {
      let width = RemoteFloat(FramedStackSize.frameWidth)
      let height = RemoteFloat(FramedStackSize.frameHeight)
      switch self {
      case .none: stack
      case .width: stack.frame(width: width)
      case .height: stack.frame(height: height)
      case .widthAndHeight: stack.frame(width: width, height: height)
      case .filledWidth: stack.frame(maxWidth: .infinity)
      case .filledWidthAndHeight: stack.frame(maxWidth: .infinity, height: height)
      }
    }

    /// `horizontal` is where the frame puts a stack narrower than itself.
    @ViewBuilder func swiftUI(
      _ stack: some View, horizontal: HorizontalAlignment
    ) -> some View {
      let width = FramedStackSize.frameWidth
      let height = FramedStackSize.frameHeight
      let alignment = Alignment(horizontal: horizontal, vertical: .center)
      switch self {
      case .none: stack
      case .width: stack.frame(width: width, alignment: alignment)
      case .height: stack.frame(height: height, alignment: alignment)
      case .widthAndHeight: stack.frame(width: width, height: height, alignment: alignment)
      case .filledWidth: stack.frame(maxWidth: .infinity, alignment: alignment)
      case .filledWidthAndHeight:
        stack.frame(maxWidth: .infinity, alignment: alignment).frame(height: height)
      }
    }
  }

  /// Where a stack puts children of different sizes across its direction.
  enum CrossAlignment: CaseIterable {
    case start, center, end
  }

  enum StackChildren: CaseIterable {
    case one, several, spacerBetween, spacerFirst

    var haveASpacer: Bool {
      switch self {
      case .one, .several: false
      case .spacerBetween, .spacerFirst: true
      }
    }
  }

  extension Paint {
    /// The red and the green child have different sizes in both directions.
    private var size: CGSize {
      switch self {
      case .red: CGSize(width: FramedStackSize.redWidth, height: FramedStackSize.redHeight)
      case .green, .blue:
        CGSize(width: FramedStackSize.greenWidth, height: FramedStackSize.greenHeight)
      }
    }

    // In a box, as a colour beside a spacer paints the row's gap too.
    var remoteChild: some RemoteView {
      RemoteZStack {
        remote.frame(width: RemoteFloat(size.width), height: RemoteFloat(size.height))
      }
    }

    var swiftUIChild: some View { swiftUI.frame(width: size.width, height: size.height) }
  }

  /// The red and the green child.
  @RemoteViewBuilder var remoteChildren: some RemoteView {
    Paint.red.remoteChild
    Paint.green.remoteChild
  }

  @ViewBuilder @MainActor var swiftUIChildren: some View {
    Paint.red.swiftUIChild
    Paint.green.swiftUIChild
  }

  /// The same stack in both libraries, before any frame.
  struct StackPair {
    var direction: StackDirection
    var alignment = CrossAlignment.center

    @RemoteViewBuilder func remote(
      @RemoteViewBuilder _ children: () -> some RemoteView
    ) -> some RemoteView {
      switch (direction, alignment) {
      case (.horizontal, .start):
        RemoteHStack(alignment: .top, spacing: FramedStackSize.spacing) { children() }
      case (.horizontal, .center): RemoteHStack(spacing: FramedStackSize.spacing) { children() }
      case (.horizontal, .end):
        RemoteHStack(alignment: .bottom, spacing: FramedStackSize.spacing) { children() }
      case (.vertical, .start):
        RemoteVStack(alignment: .leading, spacing: FramedStackSize.spacing) { children() }
      case (.vertical, .center): RemoteVStack(spacing: FramedStackSize.spacing) { children() }
      case (.vertical, .end):
        RemoteVStack(alignment: .trailing, spacing: FramedStackSize.spacing) { children() }
      }
    }

    @ViewBuilder func swiftUI(@ViewBuilder _ children: () -> some View) -> some View {
      switch direction {
      case .horizontal:
        let vertical: VerticalAlignment =
          switch alignment {
          case .start: .top
          case .center: .center
          case .end: .bottom
          }
        HStack(alignment: vertical, spacing: FramedStackSize.spacing) { children() }
      case .vertical:
        let horizontal: HorizontalAlignment =
          switch alignment {
          case .start: .leading
          case .center: .center
          case .end: .trailing
          }
        VStack(alignment: horizontal, spacing: FramedStackSize.spacing) { children() }
      }
    }
  }

  /// Where `ours` puts `paints` differently, in `direction` only when there is one.
  /// One pixel is allowed: the renderers round the half points of centring to different pixels.
  func placeDifferences(
    _ ours: ScenePicture, _ expected: ScenePicture, of paints: [Paint] = Paint.allCases,
    along direction: StackDirection? = nil
  ) -> [String] {
    let tolerance = FrameCanvas.boxTolerance
    return paints.compactMap { paint in
      let box = ours.bounds(of: paint)
      let expectedBox = expected.bounds(of: paint)
      let isSamePlace =
        if let box, let expectedBox, let direction {
          switch direction {
          case .horizontal:
            abs(box.minX - expectedBox.minX) <= tolerance
              && abs(box.maxX - expectedBox.maxX) <= tolerance
          case .vertical:
            abs(box.minY - expectedBox.minY) <= tolerance
              && abs(box.maxY - expectedBox.maxY) <= tolerance
          }
        } else {
          isSame(box, expectedBox, within: tolerance)
        }
      return isSamePlace
        ? nil : "\(paint): ours \(describe(box)), SwiftUI \(describe(expectedBox))"
    }
  }
#endif
