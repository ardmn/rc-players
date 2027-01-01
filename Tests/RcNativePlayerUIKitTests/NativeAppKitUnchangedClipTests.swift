#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Clips that are not one inset clip before every paint are drawn as before. The pictures in
  /// `Fixtures/unchanged-clips` are the player's at c7c4978c4, written by `recordsThePictures`.
  @MainActor @Suite(.serialized, RemovesWrapperPlayers()) struct NativeAppKitUnchangedClipTests {
    enum UnchangedClip: String, CaseIterable {
      case wholeBox, beforeThePadding, twoClips, afterABackground, onACanvas, onAStateLayout
      case measureVersion4
      case radiusBelowZeroInMeasureVersion4, radiusBelowZeroAndARectangularClip
      case afterARectangularClip, beforeARectangularClip, afterABorder, beforeABorder
      case afterABackgroundByID, onAContentWrapper, onTheRoot
      case offsetBeforeABackground, offsetBeforeABackgroundWithALargerRadius
      case offsetDownAndRightBeforeABackground, offsetBeforeABackgroundAfterAPadding
      case offsetBeforeABackgroundByID, offsetAfterARequiredWidth, offsetDownAfterARequiredWidth
      case roundTopLeft, roundTopRight, roundBottomLeft, roundBottomRight
      case requiredWidthAndAPaddingBeforeABackground, requiredHeightAndAPaddingBeforeABackground
      case paddingBetweenTheClipAndABackground, requiredWidthBetweenTheClipAndABackground
      case offsetBetweenAPaddedClipAndItsContent, requiredWidthBetweenAPaddingAndTheClip
      case wholeBoxInDp, roundTopLeftInDp

      private static let upAndLeft = WrapperModifier.offset(x: -6, y: -4)
      /// Past the 40 of the size before it, so the clip after it overhangs the box.
      private static let widerThanTheSize: Float = 50
      /// Inside the 40 of the size, so the background after it is narrower than the clip.
      private static let narrowerThanTheSize: Float = 20
      /// Half the height of the size: the roundest a corner can be.
      private static let largerRadius: Float = 12
      /// 10 past each side of the 40 of the size; a padding of 10 comes back to it.
      private static let requiredWidth: Float = 60
      /// 8 past the top and the bottom of the 24 of the size.
      private static let requiredHeight: Float = 40

      var fixture: String { "unchanged-clips/\(rawValue).png" }

      /// The density of a document in dp; 1 for one in pixels.
      var density: Int {
        switch self {
        case .wholeBoxInDp, .roundTopLeftInDp: 2
        default: 1
        }
      }

      /// A frame at the density: a capture into a pixel box lays a document in dp out at 1.
      @MainActor func renderedPNG() throws -> Data {
        guard density != 1 else { return try document.renderedPNG() }
        return try NativeAppKitWindowController.renderFrame(
          data: document.wireData, executionLimits: .init(), density: CGFloat(density)
        ).png
      }

      var document: WrapperDocument {
        let round = Self.largerRadius
        let padding = WrapperModifier.padding(8)
        let clip = WrapperModifier.roundedClip(radius: 12)
        let clipBelowZero = WrapperModifier.roundedClip(radius: -5)
        let smallerClip = WrapperModifier.roundedClip(radius: 6)
        let sized = WrapperModifier.size(width: 40, height: 24)
        let paint = WrapperModifier.background(.red)
        let border = WrapperModifier.border(width: 3)
        let chain: [WrapperModifier] =
          switch self {
          case .wholeBox: [clip, sized, paint]
          case .beforeThePadding: [clip, padding, sized, paint]
          case .twoClips: [padding, clip, smallerClip, sized, paint]
          case .afterABackground: [padding, paint, clip, sized]
          case .onACanvas, .onAStateLayout, .measureVersion4: [padding, clip, sized, paint]
          case .radiusBelowZeroInMeasureVersion4: [clipBelowZero, sized]
          case .radiusBelowZeroAndARectangularClip: [clipBelowZero, .clipRect, sized]
          case .afterARectangularClip: [padding, .clipRect, clip, sized, paint]
          case .beforeARectangularClip: [padding, clip, .clipRect, sized, paint]
          case .afterABorder: [padding, border, clip, sized, paint]
          case .beforeABorder: [padding, clip, border, sized, paint]
          case .afterABackgroundByID:
            [padding, .backgroundByID(colorID: WrapperVariables.backgroundColor), clip, sized]
          case .onAContentWrapper, .onTheRoot: [sized, paint]
          case .offsetBeforeABackground: [smallerClip, Self.upAndLeft, sized, paint]
          case .offsetBeforeABackgroundWithALargerRadius: [clip, Self.upAndLeft, sized, paint]
          case .offsetDownAndRightBeforeABackground:
            [smallerClip, .offset(x: 5, y: 7), sized, paint]
          case .offsetBeforeABackgroundAfterAPadding:
            [padding, smallerClip, Self.upAndLeft, sized, paint]
          case .offsetBeforeABackgroundByID:
            [
              smallerClip, Self.upAndLeft, sized,
              .backgroundByID(colorID: WrapperVariables.backgroundColor),
            ]
          case .offsetAfterARequiredWidth:
            [
              sized, .requiredWidth(Self.widerThanTheSize), smallerClip, Self.upAndLeft, sized,
              paint,
            ]
          case .offsetDownAfterARequiredWidth:
            [
              sized, .requiredWidth(Self.widerThanTheSize), smallerClip, .offset(x: 0, y: 20),
              sized, paint,
            ]
          case .roundTopLeft: [padding, .cornerClip(radii: [round, 0, 0, 0]), sized, paint]
          case .roundTopRight: [padding, .cornerClip(radii: [0, round, 0, 0]), sized, paint]
          case .roundBottomLeft: [padding, .cornerClip(radii: [0, 0, round, 0]), sized, paint]
          case .roundBottomRight: [padding, .cornerClip(radii: [0, 0, 0, round]), sized, paint]
          case .requiredWidthAndAPaddingBeforeABackground:
            [
              sized, .requiredWidth(Self.requiredWidth), smallerClip,
              .unevenPadding(left: 10, top: 0, right: 10, bottom: 0), paint,
            ]
          case .requiredHeightAndAPaddingBeforeABackground:
            [
              sized, .requiredHeight(Self.requiredHeight), smallerClip,
              .unevenPadding(left: 0, top: 8, right: 0, bottom: 8), paint,
            ]
          case .paddingBetweenTheClipAndABackground:
            [padding, smallerClip, .padding(2), sized, paint]
          case .requiredWidthBetweenTheClipAndABackground:
            [padding, smallerClip, sized, .requiredWidth(Self.narrowerThanTheSize), paint]
          case .offsetBetweenAPaddedClipAndItsContent: [padding, clip, Self.upAndLeft, sized]
          case .requiredWidthBetweenAPaddingAndTheClip:
            [padding, sized, .requiredWidth(Self.requiredWidth), clip]
          case .wholeBoxInDp: [smallerClip, sized, paint]
          case .roundTopLeftInDp: [.cornerClip(radii: [6, 0, 0, 0]), sized, paint]
          }
        let kind: WrapperKind =
          switch self {
          case .onACanvas: .canvas(draws: true)
          case .onAStateLayout: .state
          default: .box
          }
        let child =
          switch self {
          case .radiusBelowZeroInMeasureVersion4, .radiusBelowZeroAndARectangularClip:
            // Most of it is outside the box, where the clip cuts it.
            WrapperItem.node(
              .box, componentID: WrapperScene.second,
              [.offset(x: 20, y: 12), sized, .background(.blue)])
          default: WrapperScene.box(WrapperScene.second, .blue, side: WrapperScene.buttonSide)
          }
        let component = WrapperItem.node(
          kind, componentID: WrapperScene.first, chain, self == .onACanvas ? [] : [child])
        let item =
          self == .onAContentWrapper
          ? WrapperScene.parentNode([
            WrapperScene.wrapped([component], [padding, .verticalScroll, clip])
          ]) : component
        var document = WrapperDocument(
          items: [item], rootModifiers: self == .onTheRoot ? [padding, clip] : [],
          measureVersion: [.measureVersion4, .radiusBelowZeroInMeasureVersion4].contains(self)
            ? NativeSwiftMeasureVersion.enforceConstraints : NativeSwiftMeasureVersion.compositional
        )
        if density != 1 { document.dpDensity = Float(density) }
        return document
      }
    }

    /// A tenth of a channel: another macOS may smooth an edge otherwise.
    private static let channelTolerance = 26
    private nonisolated static let picturesDirectoryVariable = "RC_RECORD_UNCHANGED_CLIPS"

    @Test(arguments: UnchangedClip.allCases)
    func theClipIsDrawnAsBefore(clip: UnchangedClip) throws {
      let recorded = try DrawnPixels(png: NativeTestFixtures.data(clip.fixture))
      let page = CGRect(x: 0, y: 0, width: recorded.width, height: recorded.height)
      try #require(!recorded.points(in: page) { pixel, _ in pixel.isPainted }.isEmpty)

      let drawn = try autoreleasepool { try DrawnPixels(png: clip.renderedPNG()) }

      try #require(drawn.width == recorded.width && drawn.height == recorded.height)
      let changed = drawn.points(in: page) { pixel, centre in
        pixel.difference(from: recorded[Int(centre.x), Int(centre.y)]) > Self.channelTolerance
      }
      #expect(changed.isEmpty, "\(changed.count) px, first \(changed.first.debugDescription)")
    }

    /// Writes the pictures into the directory the variable names; run it on the base only.
    @Test(
      .enabled(if: ProcessInfo.processInfo.environment[picturesDirectoryVariable] != nil),
      arguments: UnchangedClip.allCases)
    func recordsThePictures(clip: UnchangedClip) throws {
      let directory = try #require(
        ProcessInfo.processInfo.environment[Self.picturesDirectoryVariable])

      let png = try clip.renderedPNG()

      try png.write(
        to: URL(fileURLWithPath: directory).appendingPathComponent("\(clip.rawValue).png"))
    }
  }
#endif
