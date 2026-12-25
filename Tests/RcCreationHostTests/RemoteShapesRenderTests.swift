#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import RcNativePlayerUIKit
  import SwiftUI
  import Testing

  /// The shapes on the AppKit player against SwiftUI's own rendering.
  @MainActor @Suite struct RemoteShapesRenderTests {
    /// Square points two rasterizers differ by: under the 55 between radius 0 and radius 8.
    private static let areaTolerance = 10.0
    private static let red = ShapePaint.red.remote
    private static let blue = ShapePaint.blue.remote
    private static let redSwiftUI = ShapePaint.red.swiftUI
    private static let blueSwiftUI = ShapePaint.blue.swiftUI

    enum Cell: CaseIterable {
      case rectangle, circleWide, circleTall, circleUnframed, capsuleWide, capsuleTall
      case rounded0, rounded8, rounded12, rounded20, roundedNegative
      case foregroundStyle, foregroundStyleWithFill, fillWithNoColour
      case hairlineRectangle, capsuleHeight8, circleBesideCapsule
      case literalFill, adaptiveFill, variableFill, secondaryFill
    }

    enum PaddedCell: CaseIterable {
      case circle, capsule, framedCircle
    }

    @available(macOS 14, *)
    @Test(arguments: Cell.allCases)
    func aShapeCoversWhatSwiftUIsCovers(cell: Cell) throws {
      let expected = try swiftUIShapePicture { Self.swiftUI(cell) }

      let ours = try remoteShapePicture { Self.remote(cell) }

      try #require(expected[.red] != nil || expected[.blue] != nil)
      Self.expectSame(ours, expected, .red)
      Self.expectSame(ours, expected, .blue)
    }

    /// N2: the player clamps each corner axis alone, so a large radius draws an ellipse.
    @available(macOS 14, *)
    @Test func aRadiusOverHalfTheShortSideRoundsAsSwiftUIsDoes() throws {
      let expected = try swiftUIShapePicture {
        RoundedRectangle(cornerRadius: 100, style: .circular).fill(Self.redSwiftUI)
          .frame(width: 60, height: 40)
      }

      let ours = try remoteShapePicture {
        RemoteRoundedRectangle(cornerRadius: 100).fill(Self.red).frame(width: 60, height: 40)
      }

      Self.expectSameBox(ours, expected, .red)
      withKnownIssue("N2: the AppKit player draws an ellipse") {
        Self.expectSameArea(ours, expected, .red)
      }
    }

    /// N1: the player ignores padding on a filling canvas.
    @available(macOS 14, *)
    @Test(arguments: PaddedCell.allCases)
    func aPaddedShapeCoversWhatSwiftUIsCovers(cell: PaddedCell) throws {
      let expected = try swiftUIShapePicture { Self.swiftUI(cell) }

      let ours = try remoteShapePicture { Self.remote(cell) }

      try #require(expected[.red] != nil)
      withKnownIssue("N1: padding on a filling canvas is ignored") {
        Self.expectSame(ours, expected, .red)
      }
    }

    @available(macOS 14, *)
    @Test func theViewAfterAPaddedCircleStandsWhereSwiftUIPutsIt() throws {
      let expected = try swiftUIShapePicture {
        HStack(spacing: 0) {
          Circle().fill(Self.redSwiftUI).frame(width: 24, height: 24).padding(8)
          Rectangle().fill(Self.blueSwiftUI).frame(width: 10, height: 10)
        }
      }

      let ours = try remoteShapePicture {
        RemoteHStack(spacing: 0) {
          RemoteCircle().fill(Self.red).frame(width: 24, height: 24).padding(8)
          RemoteRectangle().fill(Self.blue).frame(width: 10, height: 10)
        }
      }

      Self.expectSame(ours, expected, .blue)
      withKnownIssue("N1: the circle is drawn 40 wide") {
        Self.expectSame(ours, expected, .red)
      }
    }

    /// N3: both Swift players round every corner by the largest radius.
    @available(macOS 14, *)
    @Test(arguments: [true, false])
    func unevenCornersRoundAsSwiftUIsDo(isClip: Bool) throws {
      let corners = RemoteUnevenRoundedRectangle.roundedCorners(
        topLeading: 12, topTrailing: 0, bottomLeading: 0, bottomTrailing: 12)
      let expected = try swiftUIShapePicture {
        UnevenRoundedRectangle(
          topLeadingRadius: 12, bottomTrailingRadius: 12, style: .circular
        )
        .fill(Self.redSwiftUI)
        .frame(width: 60, height: 40)
      }

      let ours = try remoteShapePicture {
        if isClip {
          Self.red.frame(width: 60, height: 40).clipShape(corners)
        } else {
          RemoteZStack {}.frame(width: 60, height: 40).background(Self.red, in: corners)
        }
      }

      Self.expectSameBox(ours, expected, .red)
      withKnownIssue("N3: every corner gets the largest radius") {
        Self.expectSameArea(ours, expected, .red)
      }
    }

    enum Resized: CaseIterable { case circle, capsule }

    @available(macOS 14, *)
    @Test(arguments: Resized.allCases, [24.0, 40])
    func aShapeFollowsASizeHeldByAVariable(shape: Resized, side: Double) throws {
      let width = RemoteVariable("side", default: 24.0)
      let expected = try swiftUIShapePicture {
        Group {
          switch shape {
          case .circle: Circle().fill(Self.redSwiftUI)
          case .capsule: Capsule(style: .circular).fill(Self.redSwiftUI)
          }
        }
        .frame(width: side, height: 24)
      }

      let ours = try remoteShapePicture(namedValues: [width.name: .float(Float(side))]) {
        Self.resized(shape).frame(width: RemoteFloat(width), height: 24)
      }

      Self.expectSame(ours, expected, .red)
    }

    /// The note's values: SwiftUI's `ImageRenderer` draws no scroll view.
    @Test func framedCirclesInAScrollViewStandOneUnderTheOther() throws {
      let ours = try remoteShapePicture {
        RemoteScrollView {
          RemoteCircle().fill(Self.red).frame(width: 24, height: 24)
          RemoteCircle().fill(Self.blue).frame(width: 24, height: 24)
        }
      }

      let first = try #require(ours[.red]).bounds
      let second = try #require(ours[.blue]).bounds

      #expect([first.minY, first.maxY, second.minY, second.maxY] == [0, 24, 24, 48] as [CGFloat])
    }

    @Test func anUnframedCircleInAScrollViewIsAsTallAsItIsWide() throws {
      let ours = try remoteShapePicture {
        RemoteScrollView { RemoteCircle().fill(Self.red) }
      }

      let box = ours[.red]?.bounds

      withKnownIssue("A circle with no height is invisible in a vertical scroll view") {
        // SwiftUI's 100 point circle, cut off by the stage.
        #expect(box == CGRect(x: 0, y: 0, width: 100, height: 60))
      }
    }

    /// Unlike SwiftUI, which takes only the outline: AndroidX's tap area is the component's
    /// rectangle (Component.java:881-890).
    @Test(arguments: [
      CGPoint(x: 30, y: 20), CGPoint(x: 12, y: 2), CGPoint(x: 3, y: 20),
    ])
    func aTapAnywhereInACirclesFrameReachesIt(point: CGPoint) throws {
      let isOn = RemoteVariable("isOn", default: false)

      let receivers = try shapeTapReceivers(at: point) {
        RemoteCircle().fill(Self.red).frame(width: 60, height: 40)
          .onTapGesture(.toggle(isOn))
      }

      #expect(receivers == 1)
    }

    // MARK: Scenes

    @RemoteViewBuilder private static func remote(_ cell: Cell) -> some RemoteView {
      switch cell {
      case .rectangle: framed(RemoteRectangle().fill(red))
      case .circleWide: framed(RemoteCircle().fill(red))
      case .circleTall: framed(RemoteCircle().fill(red), 40, 60)
      case .circleUnframed: RemoteCircle().fill(red)
      case .capsuleWide: framed(RemoteCapsule().fill(red))
      case .capsuleTall: framed(RemoteCapsule().fill(red), 40, 60)
      case .rounded0: framed(RemoteRoundedRectangle(cornerRadius: 0).fill(red))
      case .rounded8: framed(RemoteRoundedRectangle(cornerRadius: 8).fill(red))
      case .rounded12: framed(RemoteRoundedRectangle(cornerRadius: 12).fill(red))
      case .rounded20: framed(RemoteRoundedRectangle(cornerRadius: 20).fill(red))
      case .roundedNegative: framed(RemoteRoundedRectangle(cornerRadius: -5).fill(red))
      case .foregroundStyle: framed(RemoteCircle().foregroundStyle(blue))
      case .foregroundStyleWithFill: framed(RemoteCircle().fill(red).foregroundStyle(blue))
      case .fillWithNoColour: framed(RemoteCircle().fill().foregroundStyle(blue))
      case .hairlineRectangle:
        RemoteVStack(spacing: 0) {
          RemoteRectangle().fill(blue).frame(height: 20)
          RemoteRectangle().fill(red).frame(height: 1)
        }
      case .capsuleHeight8: RemoteCapsule().fill(red).frame(height: 8)
      case .circleBesideCapsule:
        RemoteHStack(spacing: 8) {
          RemoteCircle().fill(red).frame(width: 24, height: 24)
          RemoteCapsule().fill(blue).frame(width: 40, height: 16)
        }
      case .literalFill: framed(RemoteCircle().fill(.hex(0xFF0000)))
      case .adaptiveFill:
        framed(RemoteCircle().fill(.adaptive(light: .hex(0xFF0000), dark: .hex(0x0000FF))))
      case .variableFill:
        framed(
          RemoteCircle().fill(
            .variable(RemoteVariable("tint", default: RemoteColorValue.hex(0xFF0000)))))
      case .secondaryFill: framed(RemoteCircle().fill(.secondary).foregroundStyle(red))
      }
    }

    @available(macOS 14, *)
    @ViewBuilder private static func swiftUI(_ cell: Cell) -> some View {
      switch cell {
      case .rectangle: framed(Rectangle().fill(redSwiftUI))
      case .circleWide, .literalFill, .adaptiveFill, .variableFill:
        framed(Circle().fill(redSwiftUI))
      case .circleTall: framed(Circle().fill(redSwiftUI), 40, 60)
      // A lone circle: SwiftUI centres its square in the offer.
      case .circleUnframed: framed(Circle().fill(redSwiftUI), 100, 60)
      case .capsuleWide: framed(Capsule(style: .circular).fill(redSwiftUI))
      case .capsuleTall: framed(Capsule(style: .circular).fill(redSwiftUI), 40, 60)
      case .rounded0: framed(rounded(0))
      case .rounded8: framed(rounded(8))
      case .rounded12: framed(rounded(12))
      case .rounded20: framed(rounded(20))
      case .roundedNegative: framed(rounded(-5))
      case .foregroundStyle: framed(Circle().foregroundStyle(blueSwiftUI))
      case .foregroundStyleWithFill:
        framed(Circle().fill(redSwiftUI).foregroundStyle(blueSwiftUI))
      case .fillWithNoColour: framed(Circle().fill().foregroundStyle(blueSwiftUI))
      case .hairlineRectangle:
        VStack(spacing: 0) {
          Rectangle().fill(blueSwiftUI).frame(height: 20)
          Rectangle().fill(redSwiftUI).frame(height: 1)
        }
      case .capsuleHeight8: Capsule(style: .circular).fill(redSwiftUI).frame(height: 8)
      case .circleBesideCapsule:
        HStack(spacing: 8) {
          Circle().fill(redSwiftUI).frame(width: 24, height: 24)
          Capsule(style: .circular).fill(blueSwiftUI).frame(width: 40, height: 16)
        }
      case .secondaryFill:
        framed(
          Circle().fill(AnyShapeStyle(HierarchicalShapeStyle.secondary))
            .foregroundStyle(redSwiftUI))
      }
    }

    @RemoteViewBuilder private static func remote(_ cell: PaddedCell) -> some RemoteView {
      switch cell {
      case .circle: framed(RemoteCircle().fill(red).padding(10))
      case .capsule: framed(RemoteCapsule().fill(red).padding(10))
      case .framedCircle: RemoteCircle().fill(red).frame(width: 24, height: 24).padding(8)
      }
    }

    @ViewBuilder private static func swiftUI(_ cell: PaddedCell) -> some View {
      switch cell {
      case .circle: framed(Circle().fill(redSwiftUI).padding(10))
      case .capsule: framed(Capsule(style: .circular).fill(redSwiftUI).padding(10))
      case .framedCircle: Circle().fill(redSwiftUI).frame(width: 24, height: 24).padding(8)
      }
    }

    @RemoteViewBuilder private static func resized(_ shape: Resized) -> some RemoteView {
      switch shape {
      case .circle: RemoteCircle().fill(red)
      case .capsule: RemoteCapsule().fill(red)
      }
    }

    private static func framed(
      _ view: some RemoteView, _ width: RemoteFloat = 60, _ height: RemoteFloat = 40
    ) -> some RemoteView {
      view.frame(width: width, height: height)
    }

    private static func framed(
      _ view: some View, _ width: CGFloat = 60, _ height: CGFloat = 40
    ) -> some View {
      view.frame(width: width, height: height)
    }

    /// Circular corners: SwiftUI's default is continuous, which the wire has not.
    private static func rounded(_ radius: CGFloat) -> some View {
      RoundedRectangle(cornerRadius: radius, style: .circular).fill(redSwiftUI)
    }

    // MARK: Comparing

    private static func expectSame(
      _ ours: ShapePicture, _ expected: ShapePicture, _ paint: ShapePaint,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      expectSameBox(ours, expected, paint, sourceLocation: sourceLocation)
      expectSameArea(ours, expected, paint, sourceLocation: sourceLocation)
    }

    private static func expectSameBox(
      _ ours: ShapePicture, _ expected: ShapePicture, _ paint: ShapePaint,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      #expect(
        isSameBox(
          ours[paint]?.bounds, expected[paint]?.bounds, within: ShapeStage().edgeTolerance),
        "\(paint): ours \(String(describing: ours[paint])), SwiftUI \(String(describing: expected[paint]))",
        sourceLocation: sourceLocation)
    }

    private static func expectSameArea(
      _ ours: ShapePicture, _ expected: ShapePicture, _ paint: ShapePaint,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let area = ours[paint]?.area ?? 0
      let expectedArea = expected[paint]?.area ?? 0
      #expect(
        abs(area - expectedArea) <= areaTolerance, "\(paint): \(area) is not \(expectedArea)",
        sourceLocation: sourceLocation)
    }
  }
#endif
