#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Clips that one layer can't show, and where a clip stands in its box.
  extension NativeAppKitInsetClipTests {
    private nonisolated static let boundRadius = WrapperVariables.radius
    nonisolated static let squareClips: [WrapperModifier] = [
      .roundedClip(radius: 0), .boundRoundedClip(variable: boundRadius),
    ]

    private static func blueBox(width: Float, height: Float) -> WrapperItem {
      .node(
        .box, componentID: WrapperScene.second,
        [.size(width: width, height: height), .background(.blue)])
    }

    /// The clip reaches 10 past both sides of the box (`CompositionalMeasurePolicy.java:656-676`),
    /// and the page starts with the box.
    @Test(arguments: squareClips)
    func aSquareClipWiderThanItsBoxLeavesTheContentInIt(clip: WrapperModifier) throws {
      let (width, height, widthOfTheClip) = (Float(40), Float(24), Float(60))
      let child = Self.blueBox(width: widthOfTheClip, height: height)
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [
            .size(width: width, height: height), .background(.red),
            .requiredWidth(widthOfTheClip), clip,
          ], [WrapperScene.wrapped([child])])
      ])
      document.floats[Self.boundRadius] = 0

      let picture = try WrapperPlayer(document).picture()

      #expect(picture.bounds(of: .blue) == CGRect(x: 0, y: 0, width: 50, height: 24))
    }

    /// The first clip covers 0..<40, and the second one -20..<40
    /// (`ComponentModifiers.java:646-668`, `ClipRectModifierOperation.java:43-55`).
    @Test func aSquareClipBeforeAnOffsetAndARectangularClipCutsNoContent() throws {
      let (width, height, wider) = (Float(40), Float(24), Float(60))
      let child = Self.blueBox(width: wider, height: height)

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .size(width: width, height: height), .roundedClip(radius: 0), .offset(x: -10, y: 0),
              .requiredWidth(wider), .clipRect,
            ], [WrapperScene.wrapped([child])])
        ])
      ).picture()

      #expect(picture.bounds(of: .blue) == CGRect(x: 0, y: 0, width: 40, height: 24))
    }

    /// A point more of padding takes a point of the clip (`CompositionalMeasurePolicy.java:156-168`).
    @Test(arguments: [0, 3], [true, false])
    func aClipBesideAGrowingPaddingShrinksWithoutAJump(nearInset: Int, atTheStart: Bool) throws {
      let side = 60
      let clips = try (15...45).map { padding in
        let (near, far) = (Float(nearInset), Float(padding))
        let inset: WrapperModifier =
          atTheStart
          ? .unevenPadding(left: near, top: near, right: far, bottom: far)
          : .unevenPadding(left: far, top: far, right: near, bottom: near)
        let picture = try WrapperPlayer(
          WrapperDocument(items: [
            .node(
              .box, componentID: InsetClipContent.componentID,
              [
                .size(width: Float(side), height: Float(side)), inset, .roundedClip(radius: 18),
                .fill, .background(.blue),
              ])
          ])
        ).picture()
        return try #require(picture.bounds(of: .blue))
      }
      let widths = clips.map(\.width)

      let steps = zip(widths, widths.dropFirst()).map { $0 - $1 }
      #expect(widths.first == CGFloat(side - nearInset - 15))
      #expect(steps.allSatisfy { (0...1).contains($0) }, "\(widths)")
      // The corner beside the padding that stays as it is.
      let cornerPlaces = clips.map { atTheStart ? $0.minX : $0.maxX }
      let corner = CGFloat(atTheStart ? nearInset : side - nearInset)
      #expect(cornerPlaces.allSatisfy { $0 == corner }, "\(cornerPlaces)")
    }

    nonisolated static let paddingsThatLeaveNothing: [(side: Float, padding: WrapperModifier)] = [
      (12, .padding(8)), (9, .padding(8)),
      (12, .unevenPadding(left: 12, top: 0, right: 0, bottom: 0)),
    ]

    /// What the padding leaves is never below 0 (`CompositionalMeasurePolicy.java:156-168`).
    @Test(arguments: paddingsThatLeaveNothing)
    func aPaddingAsLargeAsItsBoxLeavesNothingInTheClip(
      side: Float, padding: WrapperModifier
    ) throws {
      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .size(width: side, height: side), padding, .roundedClip(radius: 6), .fill,
              .background(.red),
            ])
        ])
      ).picture()

      #expect(picture.bounds(of: .red) == nil)
    }

    /// A wrapper gives its components away and nothing else (`LayoutComponent.java:371-375`), so
    /// content that starts before its box stays whole.
    @Test(arguments: squareClips)
    func aSquareClipOfAWrapperCutsNoContent(clip: WrapperModifier) throws {
      let (boxPlace, width, height) = (Float(20), Float(40), Float(24))
      let reach = Float(10)
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: -reach, y: 0), .size(width: width, height: height), .background(.blue)])
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [.offset(x: boxPlace, y: 0), .size(width: width, height: height)],
          [WrapperScene.wrapped([child], [clip])])
      ])
      document.floats[Self.boundRadius] = 0

      let picture = try WrapperPlayer(document).picture()

      #expect(
        picture.bounds(of: .blue)
          == CGRect(
            x: CGFloat(boxPlace - reach), y: 0, width: CGFloat(width), height: CGFloat(height)))
    }

    /// A state layout paints its branch and none of its own modifiers (`StateLayout.java:720-733`).
    @Test(arguments: squareClips)
    func aSquareClipOfAStateLayoutCutsNoContent(clip: WrapperModifier) throws {
      let (width, height, reach) = (Float(40), Float(24), Float(10))
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: reach, y: 0), .size(width: width, height: height), .background(.blue)])
      let branch = WrapperItem.node(
        .box, componentID: WrapperScene.parent, [.size(width: width, height: height)],
        [WrapperScene.wrapped([child])])
      var document = WrapperDocument(items: [
        .node(.state, componentID: InsetClipContent.componentID, [clip], [branch])
      ])
      document.floats[Self.boundRadius] = 0

      let picture = try WrapperPlayer(document).picture()

      #expect(
        picture.bounds(of: .blue)
          == CGRect(x: CGFloat(reach), y: 0, width: CGFloat(width), height: CGFloat(height)))
    }

    /// AndroidX adds the padding to the written size (`LayoutComponent.java:943-983`): its box of 60
    /// by 46 holds the child, and the player's box of 44 by 30 does not.
    @Test(arguments: squareClips)
    func aSquareClipUnderAnEarlierMeasureVersionCutsNoContent(clip: WrapperModifier) throws {
      let (padding, side) = (Float(8), Float(10))
      let (right, down) = (Float(34), Float(20))
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: right, y: down), .size(width: side, height: side), .background(.blue)])
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [clip, .padding(padding), .size(width: 44, height: 30)],
          [WrapperScene.wrapped([child])])
      ])
      document.measureVersion = NativeSwiftMeasureVersion.enforceConstraints
      document.floats[Self.boundRadius] = 0

      let picture = try WrapperPlayer(document).picture()

      #expect(
        picture.bounds(of: .blue)
          == CGRect(
            x: CGFloat(padding + right), y: CGFloat(padding + down), width: CGFloat(side),
            height: CGFloat(side)))
    }

    /// A mask around nothing but a background makes each drawing dearer.
    @Test(arguments: squareClips)
    func aSquareClipMasksOnlyWhatShowsMoreThanABackground(clip: WrapperModifier) throws {
      func isMasked(_ kind: WrapperKind, _ children: [WrapperItem]) throws -> Bool? {
        var document = WrapperDocument(items: [
          .node(
            kind, componentID: InsetClipContent.componentID,
            [clip, .size(width: 40, height: 24), .background(.red)], children)
        ])
        document.floats[Self.boundRadius] = 0
        let tree = try WrapperPlayer(document).newestTree
        return try #require(tree.componentView(withID: InsetClipContent.componentID))
          .layer?.masksToBounds
      }
      let child = WrapperScene.wrapped([Self.blueBox(width: 10, height: 10)])

      #expect(try isMasked(.box, [child]) == true)
      #expect(try isMasked(.textInput, []) == true)
      #expect(try isMasked(.box, [WrapperScene.wrapped([])]) == false)
      #expect(try isMasked(.unknownCustom, []) == false)
    }
  }
#endif
