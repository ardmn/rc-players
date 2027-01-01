#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// A clipped box in a parent that is cut itself.
  extension NativeAppKitInsetClipTests {
    private nonisolated static let sidePaddings =
      WrapperModifier.unevenPadding(left: 8, top: 0, right: 5, bottom: 0)
    private nonisolated static let smallClip = WrapperModifier.roundedClip(radius: 6)
    /// Ways to cut the content 50 wide and 8 from the left; only the first has one clip alone.
    nonisolated static let parentsThatCutTheirContent: [[WrapperModifier]] = [
      [sidePaddings, smallClip], [.clipRect, sidePaddings, smallClip],
      [sidePaddings, smallClip, .clipRect], [sidePaddings, smallClip, smallClip],
      [sidePaddings, .clipRect], [.background(.red), sidePaddings, smallClip],
    ]

    /// The child reaches 10 past both sides of the clip (`CompositionalMeasurePolicy.java:656-676`,
    /// `ComponentModifiers.java:658-668`).
    @Test(arguments: parentsThatCutTheirContent, [[smallClip], [.clipRect, smallClip]])
    func aWideChildStaysOutOfThePaddingOfItsBox(
      parent: [WrapperModifier], clips: [WrapperModifier]
    ) throws {
      let (width, height) = (Float(50), Float(24))
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.requiredWidth(width + 20)] + clips + [
          .size(width: width, height: height), .background(.blue),
        ])

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            parent + [.size(width: width, height: 44)], [WrapperScene.wrapped([child])])
        ])
      ).picture()
      let shown = try #require(picture.bounds(of: .blue))

      #expect(shown == CGRect(x: 8, y: 0, width: CGFloat(width), height: CGFloat(height)))
    }

    /// The blue square lies outside the rounded corner of the parent's clip
    /// (`AndroidPaintContext.java:1530-1552`). One layer can't show the two clips of the parent, so
    /// the child's own clip, which is less round, must not show it.
    @Test(arguments: [[], [WrapperModifier.clipRect]])
    func aSmallRoundChildStaysHiddenInTheCornerOfItsParent(furtherClip: [WrapperModifier]) throws {
      let (radius, side) = (Float(50), Float(100))
      let square = WrapperItem.node(
        .box, componentID: WrapperScene.third,
        [.size(width: 8, height: 8), .background(.blue)])
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [
          .unevenPadding(left: 0, top: 0, right: 80, bottom: 0), .roundedClip(radius: radius),
          .size(width: 20, height: side),
          .unevenPadding(left: 6, top: 2, right: 0, bottom: 0),
        ], [WrapperScene.wrapped([square])])

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .unevenPadding(left: 20, top: 20, right: 0, bottom: 0), .roundedClip(radius: radius),
            ] + furtherClip + [.size(width: side, height: side)],
            [WrapperScene.wrapped([child])])
        ])
      ).picture()

      #expect(picture.bounds(of: .blue) == nil)
    }

    /// The clip is 180 in a box of 600 and has the radius 90 (`AndroidPaintContext.java:1530-1552`).
    /// Its corner lies inside the box's, and the square inside both.
    @Test func aSquareInTheCornerOfASmallClipShows() throws {
      let side = 600
      let (start, end) = (Float(30), Float(390))
      let square = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: 29, y: 29), .size(width: 4, height: 4), .background(.blue)])
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .size(width: Float(side), height: Float(side)),
              .unevenPadding(left: start, top: start, right: end, bottom: end),
              .roundedClip(radius: 180), .fill,
            ], [WrapperScene.wrapped([square])])
        ]))

      player.resize(side)
      let shown = try player.picture().bounds(of: .blue)

      #expect(shown == CGRect(x: 59, y: 59, width: 4, height: 4))
    }

    /// The smaller box is cut at its whole side, and the clip in the larger box has the same size.
    /// The child fills 40 of 48 (`CompositionalMeasurePolicy.java:968-983`).
    @Test func aBoxGrowsUntilTheClipIsCutInItsPlaceAndShrinksAgain() throws {
      let (padding, smaller, radius) = (8, 40, 18)
      let larger = smaller + padding
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second, [.fill, .background(.blue)])
      let inset = WrapperModifier.unevenPadding(
        left: 0, top: 0, right: Float(padding), bottom: Float(padding))
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [inset, .roundedClip(radius: Float(radius)), .fill], [WrapperScene.wrapped([child])])
        ]))

      player.resize(smaller)
      let before = try player.picture().bounds(of: .blue)
      player.resize(larger)
      let misplaced = try player.pixelsThatDiffer(
        from: RoundedShape(
          CGRect(x: 0, y: 0, width: smaller, height: smaller), radius: CGFloat(radius)))
      player.resize(smaller)
      let after = try player.picture().bounds(of: .blue)

      #expect(before == CGRect(x: 0, y: 0, width: 32, height: 32))
      #expect(misplaced.isEmpty, "\(misplaced.count) px")
      #expect(after == before)
    }

    /// Each box answers in its own clip's place: 8 and 6 from the left, 5 and 7 from the top.
    @Test func aPressReachesABoxInsetInAnotherInsetBox() throws {
      let pressed = CGRect(x: 14, y: 12, width: 20, height: 16)
      let inner = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [
          .unevenPadding(left: 6, top: 7, right: 0, bottom: 0), .roundedClip(radius: 4),
          .click(action: WrapperScene.second),
          .size(width: Float(pressed.width), height: Float(pressed.height)), .background(.blue),
        ])
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .unevenPadding(left: 8, top: 5, right: 0, bottom: 0), .roundedClip(radius: 4),
              .size(width: 60, height: 50),
            ], [WrapperScene.wrapped([inner])])
        ]))

      for x in stride(from: CGFloat(1), to: 60, by: 4) {
        for y in stride(from: CGFloat(1), to: 50, by: 4) {
          let point = CGPoint(x: x, y: y)
          let events = try player.press(at: point)
          #expect(
            events == (pressed.contains(point) ? [action(WrapperScene.second)] : []), "\(point)")
        }
      }
    }

    /// The backgrounds stand at different places of the two chains: the outer box after one padding,
    /// the inner one after two.
    @Test func aClippedBoxInAClippedBoxKeepsItsOwnBackground() throws {
      let (outer, inner) = (Float(4), Float(2))
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [
          .padding(inner), .padding(inner), .roundedClip(radius: 2), .background(.blue),
          .size(width: 10, height: 10),
        ])

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .padding(outer), .roundedClip(radius: 6), .background(.red), .padding(outer),
              .size(width: 32, height: 20),
            ], [WrapperScene.wrapped([child])])
        ])
      ).picture()

      #expect(picture.bounds(of: .red) == CGRect(x: 4, y: 4, width: 40, height: 28))
      #expect(picture.bounds(of: .blue) == CGRect(x: 12, y: 12, width: 10, height: 10))
    }
  }
#endif
