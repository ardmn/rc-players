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
    /// The input matrix's frame, turned for the tall cells.
    private static let long: CGFloat = 60
    private static let short: CGFloat = 40
    private static let stageWidth: CGFloat = 100
    private static let dot: CGFloat = 24
    private static let pillWidth: CGFloat = 40
    private static let pillHeight: CGFloat = 16
    private static let rowSpacing = 8.0
    private static let outerPadding: CGFloat = 8
    private static let innerPadding: CGFloat = 10
    private static let markerSide: CGFloat = 10
    private static let barHeight: CGFloat = 8
    private static let blueBarHeight: CGFloat = 20
    private static let smallRadius = 8.0
    private static let mediumRadius = 12.0
    private static let halfShort = 20.0
    private static let negativeRadius = -5.0
    private static let hugeRadius = 100.0
    /// The usual ones, then two where a limit of 100 000 points would pass the players'.
    nonisolated private static let displayScales: [Double] =
      [1, 2, 3, 11, 100]  // lint-ok: see above
    private static let largestScaleAtFullSize = 11.0
    private static let radiiBeyondAnyView = [Double.infinity, 1e300, 1e6]
    private static let redValue = RemoteColorValue.hex(0xFF0000)  // lint-ok: a primary
    private static let darkValue = RemoteColorValue.hex(0x0000FF)  // lint-ok: a primary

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
        RoundedRectangle(cornerRadius: Self.hugeRadius, style: .circular).fill(Self.redSwiftUI)
          .frame(width: Self.long, height: Self.short)
      }

      let ours = try remoteShapePicture {
        Self.framed(RemoteRoundedRectangle(cornerRadius: Self.hugeRadius).fill(Self.red))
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
          Circle().fill(Self.redSwiftUI).frame(width: Self.dot, height: Self.dot)
            .padding(Self.outerPadding)
          Rectangle().fill(Self.blueSwiftUI)
            .frame(width: Self.markerSide, height: Self.markerSide)
        }
      }

      let ours = try remoteShapePicture {
        RemoteHStack(spacing: 0) {
          RemoteCircle().fill(Self.red)
            .frame(width: RemoteFloat(Float(Self.dot)), height: RemoteFloat(Float(Self.dot)))
            .padding(RemoteFloat(Float(Self.outerPadding)))
          RemoteRectangle().fill(Self.blue)
            .frame(
              width: RemoteFloat(Float(Self.markerSide)),
              height: RemoteFloat(Float(Self.markerSide)))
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
        .frame(width: Self.long, height: Self.short)
      }

      let ours = try remoteShapePicture {
        if isClip {
          Self.framed(Self.red).clipShape(corners)
        } else {
          Self.framed(RemoteZStack {}).background(Self.red, in: corners)
        }
      }

      Self.expectSameBox(ours, expected, .red)
      withKnownIssue("N3: every corner gets the largest radius") {
        Self.expectSameArea(ours, expected, .red)
      }
    }

    enum HugeRadiusPath: CaseIterable { case fill, background, clip }

    /// The players refuse a coordinate over 1 000 000 pixels, so a huge radius must not reach them.
    @available(macOS 14, *)
    @Test(arguments: HugeRadiusPath.allCases, displayScales)
    func aHugeRadiusIsDrawnAsSwiftUIsIs(path: HugeRadiusPath, scale: Double) throws {
      let unit = Self.unit(atScale: scale)
      let stage = ShapeStage(width: 100 * unit, height: 60 * unit, scale: scale)
      for radius in Self.radiiBeyondAnyView {
        let expected = try swiftUIShapePicture(stage) {
          Self.swiftUI(path, radius: radius, unit: unit)
        }

        let ours = try remoteShapePicture(stage) { Self.remote(path, radius: radius, unit: unit) }

        try #require(expected[.red] != nil)
        Self.expectSameBox(ours, expected, .red, stage: stage)
        if path == .background {
          withKnownIssue("N2: the AppKit player draws an ellipse") {
            Self.expectSameArea(ours, expected, .red, unit: unit)
          }
        } else {
          Self.expectSameArea(ours, expected, .red, unit: unit)
        }
      }
    }

    @Test(arguments: [true, false], displayScales)
    func unevenCornersBeyondLimitsAreDrawn(isClip: Bool, scale: Double) throws {
      let corners = RemoteUnevenRoundedRectangle.roundedCorners(
        topLeading: .infinity, topTrailing: Self.negativeRadius,
        bottomLeading: Self.radiiBeyondAnyView[1],
        bottomTrailing: Self.radiiBeyondAnyView[2])

      let unit = Self.unit(atScale: scale)
      let ours = try remoteShapePicture(
        ShapeStage(width: 100 * unit, height: 60 * unit, scale: scale)
      ) {
        if isClip {
          Self.framed(Self.red, unit: unit).clipShape(corners)
        } else {
          Self.framed(RemoteZStack {}, unit: unit).background(Self.red, in: corners)
        }
      }

      #expect(ours[.red] != nil)
    }

    /// A hundredth of the pixels at the largest scale, which would else take a minute a picture.
    private static func unit(atScale scale: Double) -> CGFloat {
      scale > largestScaleAtFullSize ? 0.1 : 1
    }

    @RemoteViewBuilder private static func remote(
      _ path: HugeRadiusPath, radius: Double, unit: CGFloat
    ) -> some RemoteView {
      let shape = RemoteRoundedRectangle(cornerRadius: radius)
      switch path {
      case .fill: framed(shape.fill(red), unit: unit)
      case .background: framed(RemoteZStack {}, unit: unit).background(red, in: shape)
      case .clip: framed(red, unit: unit).clipShape(shape)
      }
    }

    @available(macOS 14, *)
    @ViewBuilder private static func swiftUI(
      _ path: HugeRadiusPath, radius: Double, unit: CGFloat
    ) -> some View {
      let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
      let size = CGSize(width: long * unit, height: short * unit)
      switch path {
      case .fill, .background: shape.fill(redSwiftUI).frame(width: size.width, height: size.height)
      case .clip:
        Rectangle().fill(redSwiftUI).frame(width: size.width, height: size.height).clipShape(shape)
      }
    }

    private static func framed(_ view: some RemoteView, unit: CGFloat) -> some RemoteView {
      view.frame(
        width: RemoteFloat(Float(long * unit)), height: RemoteFloat(Float(short * unit)))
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
          RemoteCircle().fill(Self.red)
            .frame(width: RemoteFloat(Float(Self.dot)), height: RemoteFloat(Float(Self.dot)))
          RemoteCircle().fill(Self.blue)
            .frame(width: RemoteFloat(Float(Self.dot)), height: RemoteFloat(Float(Self.dot)))
        }
      }

      let first = try #require(ours[.red]).bounds
      let second = try #require(ours[.blue]).bounds

      #expect(
        [first.minY, first.maxY, second.minY, second.maxY] == [0, Self.dot, Self.dot, 2 * Self.dot])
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
    /// rectangle (Component.java:1562-1570, at 81a15b38f0c7).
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
      case .circleTall: framed(RemoteCircle().fill(red), isTurned: true)
      case .circleUnframed: RemoteCircle().fill(red)
      case .capsuleWide: framed(RemoteCapsule().fill(red))
      case .capsuleTall: framed(RemoteCapsule().fill(red), isTurned: true)
      case .rounded0: framed(RemoteRoundedRectangle(cornerRadius: 0).fill(red))
      case .rounded8: framed(RemoteRoundedRectangle(cornerRadius: smallRadius).fill(red))
      case .rounded12: framed(RemoteRoundedRectangle(cornerRadius: mediumRadius).fill(red))
      case .rounded20: framed(RemoteRoundedRectangle(cornerRadius: halfShort).fill(red))
      case .roundedNegative: framed(RemoteRoundedRectangle(cornerRadius: negativeRadius).fill(red))
      case .foregroundStyle: framed(RemoteCircle().foregroundStyle(blue))
      case .foregroundStyleWithFill: framed(RemoteCircle().fill(red).foregroundStyle(blue))
      case .fillWithNoColour: framed(RemoteCircle().fill().foregroundStyle(blue))
      case .hairlineRectangle:
        RemoteVStack(spacing: 0) {
          RemoteRectangle().fill(blue).frame(height: RemoteFloat(Float(blueBarHeight)))
          RemoteRectangle().fill(red).frame(height: 1)
        }
      case .capsuleHeight8: RemoteCapsule().fill(red).frame(height: RemoteFloat(Float(barHeight)))
      case .circleBesideCapsule:
        RemoteHStack(spacing: rowSpacing) {
          RemoteCircle().fill(red).frame(
            width: RemoteFloat(Float(dot)), height: RemoteFloat(Float(dot)))
          RemoteCapsule().fill(blue)
            .frame(width: RemoteFloat(Float(pillWidth)), height: RemoteFloat(Float(pillHeight)))
        }
      case .literalFill: framed(RemoteCircle().fill(RemoteColor(redValue)))
      case .adaptiveFill:
        framed(RemoteCircle().fill(.adaptive(light: redValue, dark: darkValue)))
      case .variableFill:
        framed(
          RemoteCircle().fill(
            .variable(RemoteVariable("tint", default: redValue))))
      case .secondaryFill: framed(RemoteCircle().fill(.secondary).foregroundStyle(red))
      }
    }

    @available(macOS 14, *)
    @ViewBuilder private static func swiftUI(_ cell: Cell) -> some View {
      switch cell {
      case .rectangle: framed(Rectangle().fill(redSwiftUI))
      case .circleWide, .literalFill, .adaptiveFill, .variableFill:
        framed(Circle().fill(redSwiftUI))
      case .circleTall: framed(Circle().fill(redSwiftUI), isTurned: true)
      // A lone circle: SwiftUI centres its square in the offer.
      case .circleUnframed: Circle().fill(redSwiftUI).frame(width: stageWidth, height: long)
      case .capsuleWide: framed(Capsule(style: .circular).fill(redSwiftUI))
      case .capsuleTall: framed(Capsule(style: .circular).fill(redSwiftUI), isTurned: true)
      case .rounded0: framed(rounded(0))
      case .rounded8: framed(rounded(smallRadius))
      case .rounded12: framed(rounded(mediumRadius))
      case .rounded20: framed(rounded(halfShort))
      case .roundedNegative: framed(rounded(negativeRadius))
      case .foregroundStyle: framed(Circle().foregroundStyle(blueSwiftUI))
      case .foregroundStyleWithFill:
        framed(Circle().fill(redSwiftUI).foregroundStyle(blueSwiftUI))
      case .fillWithNoColour: framed(Circle().fill().foregroundStyle(blueSwiftUI))
      case .hairlineRectangle:
        VStack(spacing: 0) {
          Rectangle().fill(blueSwiftUI).frame(height: blueBarHeight)
          Rectangle().fill(redSwiftUI).frame(height: 1)
        }
      case .capsuleHeight8: Capsule(style: .circular).fill(redSwiftUI).frame(height: barHeight)
      case .circleBesideCapsule:
        HStack(spacing: rowSpacing) {
          Circle().fill(redSwiftUI).frame(width: dot, height: dot)
          Capsule(style: .circular).fill(blueSwiftUI).frame(width: pillWidth, height: pillHeight)
        }
      case .secondaryFill:
        framed(
          Circle().fill(AnyShapeStyle(HierarchicalShapeStyle.secondary))
            .foregroundStyle(redSwiftUI))
      }
    }

    @RemoteViewBuilder private static func remote(_ cell: PaddedCell) -> some RemoteView {
      switch cell {
      case .circle: framed(RemoteCircle().fill(red).padding(RemoteFloat(Float(innerPadding))))
      case .capsule: framed(RemoteCapsule().fill(red).padding(RemoteFloat(Float(innerPadding))))
      case .framedCircle:
        RemoteCircle().fill(red).frame(
          width: RemoteFloat(Float(dot)), height: RemoteFloat(Float(dot))
        ).padding(RemoteFloat(Float(outerPadding)))
      }
    }

    @ViewBuilder private static func swiftUI(_ cell: PaddedCell) -> some View {
      switch cell {
      case .circle: framed(Circle().fill(redSwiftUI).padding(innerPadding))
      case .capsule: framed(Capsule(style: .circular).fill(redSwiftUI).padding(innerPadding))
      case .framedCircle:
        Circle().fill(redSwiftUI).frame(width: dot, height: dot).padding(outerPadding)
      }
    }

    @RemoteViewBuilder private static func resized(_ shape: Resized) -> some RemoteView {
      switch shape {
      case .circle: RemoteCircle().fill(red)
      case .capsule: RemoteCapsule().fill(red)
      }
    }

    private static func framed(
      _ view: some RemoteView, isTurned: Bool = false
    ) -> some RemoteView {
      view.frame(
        width: RemoteFloat(Float(isTurned ? short : long)),
        height: RemoteFloat(Float(isTurned ? long : short)))
    }

    private static func framed(_ view: some View, isTurned: Bool = false) -> some View {
      view.frame(width: isTurned ? short : long, height: isTurned ? long : short)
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
      stage: ShapeStage = ShapeStage(), sourceLocation: SourceLocation = #_sourceLocation
    ) {
      #expect(
        isSameBox(
          ours[paint]?.bounds, expected[paint]?.bounds, within: stage.edgeTolerance),
        "\(paint): ours \(String(describing: ours[paint])), SwiftUI \(String(describing: expected[paint]))",
        sourceLocation: sourceLocation)
    }

    private static func expectSameArea(
      _ ours: ShapePicture, _ expected: ShapePicture, _ paint: ShapePaint, unit: CGFloat = 1,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let area = ours[paint]?.area ?? 0
      let expectedArea = expected[paint]?.area ?? 0
      #expect(
        abs(area - expectedArea) <= areaTolerance * unit * unit,
        "\(paint): \(area) is not \(expectedArea)",
        sourceLocation: sourceLocation)
    }
  }
#endif
