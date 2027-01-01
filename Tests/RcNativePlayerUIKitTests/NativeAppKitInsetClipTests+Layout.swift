#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Clips that one layer can't show, and what the layout keeps for a clip.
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

    /// The child reaches 10 past both sides of the clip, and the rectangle before the padding cuts
    /// nothing of it (`ComponentModifiers.java:658-668`).
    @Test(arguments: [[], [WrapperModifier.clipRect]])
    func aWideChildStaysOutOfThePaddingOfItsBox(before: [WrapperModifier]) throws {
      let (width, height, radius) = (Float(50), Float(24), Float(6))
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [
          .requiredWidth(width + 20), .roundedClip(radius: radius),
          .size(width: width, height: height), .background(.blue),
        ])

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            before + [
              .unevenPadding(left: 8, top: 0, right: 5, bottom: 0), .roundedClip(radius: radius),
              .size(width: width, height: 44),
            ], [WrapperScene.wrapped([child])])
        ])
      ).picture()

      #expect(picture.bounds(of: .blue) == CGRect(x: 8, y: 0, width: 50, height: 24))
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
          #expect(events.isEmpty != pressed.contains(point), "\(point)")
        }
      }
    }

    /// Nothing but the offset moves the content from the clip, which covers 0..<40
    /// (`ComponentModifiers.java:646-668`).
    @Test func anOffsetAloneMovesTheContentUnderTheClip() throws {
      let (width, height) = (Float(40), Float(24))
      let child = Self.blueBox(width: width, height: height)

      let picture = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .roundedClip(radius: 6), .offset(x: 5, y: 0), .size(width: width, height: height),
            ], [WrapperScene.wrapped([child])])
        ])
      ).picture()

      #expect(picture.bounds(of: .blue) == CGRect(x: 5, y: 0, width: 35, height: 24))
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

    /// The box of a field never changes by itself, so its containers are measured once.
    @Test func aClipAroundAFieldIsPlacedFromTheKeptMeasurement() throws {
      let field = WrapperItem.node(
        .textInput, componentID: WrapperScene.second, [.size(width: 20, height: 10)])
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [.padding(8), .roundedClip(radius: 6), .size(width: 40, height: 24)],
            [WrapperScene.wrapped([field])])
        ]))
      let component = try #require(
        player.newestTree.componentView(withID: InsetClipContent.componentID))
      let item = try #require(component as? any NativeLayoutItem)

      #expect(!item.layoutCache.compositional.isEmpty)
      #expect(component.frame == CGRect(x: 8, y: 8, width: 40, height: 24))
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
