#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import ObjectiveC
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// An inset clip while the document plays: a new padding, presses, the order of its children and
  /// what VoiceOver finds.
  @MainActor @Suite(.serialized, RemovesWrapperPlayers()) struct NativeAppKitInsetClipPlayTests {
    /// The block malloc hands out for a component view; past it every component costs the next.
    private static let componentViewBlock = 2048
    /// What a snapshot of one component took before it held an inset clip.
    private static let snapshotBytes = 944
    private static let inset: Float = 8
    private nonisolated static let clipRadius: Float = 12
    private static let contentSize = CGSize(width: 40, height: 24)
    private static let sized = WrapperModifier.size(
      width: Float(contentSize.width), height: Float(contentSize.height))

    @Test func aComponentViewStaysInItsBlockOfMemory() throws {
      let player = try WrapperPlayer(ClickPlace.onTheChild.document)

      let component = try #require(
        player.newestTree.componentView(withID: WrapperScene.first))
      let size = class_getInstanceSize(type(of: component))

      #expect(size <= Self.componentViewBlock, "\(size) bytes")
    }

    @Test func aSnapshotOfAComponentTakesNoMoreMemoryForItsInsetClip() {
      #expect(MemoryLayout<NativeSwiftNodeSnapshot>.stride <= Self.snapshotBytes)
    }

    /// AndroidX reads the padding again before it paints (`ComponentModifiers.java:642-645`).
    @Test func theClipFollowsAPaddingTheDocumentChanges() throws {
      let padding = WrapperVariables.padding
      var document = WrapperScene.document(
        [
          .node(
            .box, componentID: WrapperScene.first,
            [
              .boundPadding(variable: padding), .roundedClip(radius: Self.clipRadius), Self.sized,
              .background(.red),
            ])
        ], write: .float(variable: padding, newValue: 0),
        back: .float(variable: padding, newValue: Self.inset))
      document.floats[padding] = Self.inset
      let player = try WrapperPlayer(document)
      let openedView = player.newestTree.componentView(withID: WrapperScene.first)
      func clip(insetBy inset: Float) -> RoundedShape {
        let origin = CGPoint(x: Int(inset), y: Int(inset))
        return RoundedShape(
          CGRect(origin: origin, size: Self.contentSize), radius: CGFloat(Self.clipRadius))
      }

      let opened = try player.pixelsThatDiffer(from: clip(insetBy: Self.inset))
      try player.press(component: WrapperScene.toggle)
      let withoutPadding = try player.pixelsThatDiffer(from: clip(insetBy: 0))
      try player.press(component: WrapperScene.restore)
      let paddedAgain = try player.pixelsThatDiffer(from: clip(insetBy: Self.inset))

      #expect(opened.isEmpty, "opened: \(opened.count) px")
      #expect(withoutPadding.isEmpty, "padding 0: \(withoutPadding.count) px")
      #expect(paddedAgain.isEmpty, "padding 8 again: \(paddedAgain.count) px")
      #expect(openedView != nil)
      #expect(player.newestTree.componentView(withID: WrapperScene.first) === openedView)
    }

    /// AndroidX reads a radius given by a variable for each frame (`DrawBase4.java:76-80`), and cuts
    /// at one of 0 too (`AndroidPaintContext.java:1530-1552`).
    @Test(arguments: [clipRadius / 2, 0])
    func theClipFollowsARadiusTheDocumentChanges(smaller: Float) throws {
      let radius = WrapperVariables.radius
      let overTheLeftEdge = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: -4, y: 0), Self.sized, .background(.red)])
      var document = WrapperScene.document(
        [
          .node(
            .box, componentID: WrapperScene.first,
            [
              .padding(Self.inset), .boundRoundedClip(variable: radius), Self.sized,
              .background(.red),
            ], [overTheLeftEdge])
        ], write: .float(variable: radius, newValue: smaller),
        back: .float(variable: radius, newValue: Self.clipRadius))
      document.floats[radius] = Self.clipRadius
      let player = try WrapperPlayer(document)
      let origin = CGPoint(x: Int(Self.inset), y: Int(Self.inset))
      let clip = CGRect(origin: origin, size: Self.contentSize)

      let presses = [
        (nil, Self.clipRadius), (WrapperScene.toggle, smaller),
        (WrapperScene.restore, Self.clipRadius),
      ]
      for (component, radius) in presses {
        if let component { try player.press(component: component) }
        let misplaced = try player.pixelsThatDiffer(
          from: RoundedShape(clip, radius: CGFloat(radius)))

        #expect(misplaced.isEmpty, "radius \(radius): \(misplaced.count) px")
      }
    }

    /// The box and the clip keep their size, and only the place of the component changes.
    @Test func theClipMovesWithItsComponent() throws {
      let padding = WrapperVariables.padding
      let clipped = WrapperItem.node(
        .box, componentID: WrapperScene.first,
        [
          .padding(Self.inset), .roundedClip(radius: Self.clipRadius), Self.sized,
          .background(.red),
        ])
      var document = WrapperScene.document(
        [
          .node(
            .box, componentID: WrapperScene.parent, [.boundPadding(variable: padding)],
            [WrapperScene.wrapped([clipped])])
        ], write: .float(variable: padding, newValue: Self.inset),
        back: .float(variable: padding, newValue: 0))
      document.floats[padding] = 0
      let player = try WrapperPlayer(document)
      func clip(at offset: CGFloat) -> RoundedShape {
        RoundedShape(
          CGRect(origin: CGPoint(x: offset, y: offset), size: Self.contentSize),
          radius: CGFloat(Self.clipRadius))
      }
      let own = CGFloat(Self.inset)

      let opened = try player.pixelsThatDiffer(from: clip(at: own))
      try player.press(component: WrapperScene.toggle)
      let moved = try player.pixelsThatDiffer(from: clip(at: own + own))
      try player.press(component: WrapperScene.restore)
      let back = try player.pixelsThatDiffer(from: clip(at: own))

      #expect(opened.isEmpty, "opened: \(opened.count) px")
      #expect(moved.isEmpty, "moved: \(moved.count) px")
      #expect(back.isEmpty, "back: \(back.count) px")
    }

    /// An offset after the clip moves the content and not the clip
    /// (`ComponentModifiers.java:646-659`), with the box as large as before.
    @Test func theClipStaysWhenTheDocumentMovesItsContent() throws {
      let offset = WrapperVariables.offsetX
      let moved = Float(4)  // lint-ok: R13 under the padding
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second, [Self.sized, .background(.red)])
      let clipped = WrapperItem.node(
        .box, componentID: WrapperScene.first,
        [
          .padding(Self.inset), .roundedClip(radius: Self.clipRadius),
          .boundOffsetX(variable: offset), Self.sized,
        ], [WrapperScene.wrapped([child])])
      let player = try WrapperPlayer(
        WrapperScene.document(
          [clipped], write: .float(variable: offset, newValue: moved),
          back: .float(variable: offset, newValue: 0)))
      let clip = RoundedShape(
        CGRect(
          origin: CGPoint(x: Int(Self.inset), y: Int(Self.inset)), size: Self.contentSize),
        radius: CGFloat(Self.clipRadius))

      let opened = try player.pixelsThatDiffer(from: clip)
      try player.press(component: WrapperScene.toggle)
      let outside = try player.pixelsThatDiffer(from: clip, isSolid: false)
      let content = try player.picture().bounds(of: .red)
      try player.press(component: WrapperScene.restore)
      let restored = try player.pixelsThatDiffer(from: clip)

      #expect(opened.isEmpty, "opened: \(opened.count) px")
      #expect(outside.isEmpty, "content moved: \(outside.count) px outside the clip")
      // Its left edge moved by the offset, and the clip cuts its right one.
      #expect(content == CGRect(x: 12, y: 8, width: 36, height: 24))
      #expect(restored.isEmpty, "restored: \(restored.count) px")
    }

    /// Where the click stands in the chain.
    enum ClickPlace: CaseIterable {
      case beforeThePadding, beforeTheClip, afterTheClip, onTheChild

      private static let wholeBox = CGRect(x: 0, y: 0, width: 56, height: 40)
      private static let insideThePadding = CGRect(x: 8, y: 8, width: 40, height: 24)

      /// What a press answers in: a click's own frame, and no clip (`Component.java:1610-1669`).
      var pressed: CGRect { self == .beforeThePadding ? Self.wholeBox : Self.insideThePadding }

      var receiver: Int { self == .onTheChild ? WrapperScene.second : WrapperScene.first }

      @MainActor var document: WrapperDocument {
        let click = WrapperModifier.click(action: receiver)
        let padding = WrapperModifier.padding(NativeAppKitInsetClipPlayTests.inset)
        let clip = WrapperModifier.roundedClip(radius: NativeAppKitInsetClipPlayTests.clipRadius)
        let sized = NativeAppKitInsetClipPlayTests.sized
        let chain: [WrapperModifier] =
          switch self {
          case .beforeThePadding: [click, padding, clip, sized]
          case .beforeTheClip: [padding, click, clip, sized]
          case .afterTheClip: [padding, clip, click, sized]
          case .onTheChild: [padding, clip, sized]
          }
        let child = WrapperItem.node(
          .box, componentID: WrapperScene.second,
          [sized, .background(.blue)] + (self == .onTheChild ? [click] : []))
        return WrapperDocument(
          items: [
            .node(.box, componentID: WrapperScene.first, chain, [WrapperScene.wrapped([child])])
          ])
      }
    }

    /// Every fifth point, none on an edge, to beyond the box on both axes.
    private static let grid = stride(from: 4, to: 64, by: 5).flatMap { y in
      stride(from: 4, to: 64, by: 5).map { x in CGPoint(x: x, y: y) }
    }

    @Test(arguments: ClickPlace.allCases)
    func aPressAnswersInTheFrameOfItsClick(click: ClickPlace) throws {
      let player = try WrapperPlayer(click.document)

      for point in Self.grid {
        let events = try player.press(at: point)

        #expect(
          events == (click.pressed.contains(point) ? [action(click.receiver)] : []), "\(point)")
      }
    }

    /// A clip cuts no press (`Component.java:1610-1669`).
    @Test func aChildMovedIntoThePaddingIsPressedThere() throws {
      let outOfTheClip = -Self.inset
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [
          .offset(x: outOfTheClip, y: outOfTheClip), Self.sized,
          .click(action: WrapperScene.second),
        ])
      let parent = WrapperItem.node(
        .box, componentID: WrapperScene.first,
        [.padding(Self.inset), .roundedClip(radius: Self.clipRadius), Self.sized],
        [WrapperScene.wrapped([child])])
      let player = try WrapperPlayer(WrapperDocument(items: [parent]))
      let insideThePadding = CGPoint(x: Int(Self.inset) / 2, y: Int(Self.inset) / 2)

      let events = try player.press(at: insideThePadding)

      #expect(events == [action(WrapperScene.second)])
    }

    /// AndroidX paints children by `zIndex` (`LayoutComponent.java:845-862`).
    @Test func aChildWithNegativeZIsDrawnBehindItsSiblingInTheClip() throws {
      // Each child reaches past the other, so both are seen whichever is drawn over.
      func child(_ componentID: Int, _ color: WrapperColor, x: Float, z: Float) -> WrapperItem {
        .node(
          .box, componentID: componentID,
          [
            .zIndex(z), .offset(x: x, y: 0),
            .size(width: 30, height: Float(Self.contentSize.height)), .background(color),
          ])
      }
      let clipped = WrapperItem.node(
        .box, componentID: WrapperScene.first,
        [.padding(Self.inset), .roundedClip(radius: Self.clipRadius), Self.sized],
        [
          WrapperScene.wrapped([
            child(WrapperScene.second, .red, x: 0, z: 0),
            child(WrapperScene.third, .blue, x: 10, z: -1),
          ])
        ])

      let picture = try WrapperPlayer(WrapperDocument(items: [clipped])).picture()

      #expect(picture.bounds(of: .red) != nil)
      #expect(picture.bounds(of: .blue) != nil)
      withKnownIssue("the Mac player draws siblings in the order of the document") {
        #expect(picture.bounds(of: .red) == CGRect(x: 8, y: 8, width: 30, height: 24))
        #expect(picture.bounds(of: .blue) == CGRect(x: 38, y: 8, width: 10, height: 24))
      }
    }

    @Test func voiceOverFindsNothingInAClipUnderAHiddenParent() throws {
      let button = WrapperScene.box(
        WrapperScene.second,
        [.semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true)])
      let clipped = WrapperItem.node(
        .box, componentID: WrapperScene.first,
        [.padding(Self.inset), .roundedClip(radius: Self.clipRadius), Self.sized],
        [WrapperScene.wrapped([button])])
      let (hide, show) = WrapperScene.hiding
      let player = try WrapperPlayer(
        WrapperScene.document(
          [
            WrapperScene.parentNode(
              .box, [.visibility(variable: WrapperVariables.firstVisibility)],
              [WrapperScene.wrapped([clipped])])
          ], write: hide, back: show))

      let shown = player.spokenTexts
      try player.press(component: WrapperScene.toggle)
      let hidden = player.spokenTexts

      #expect(shown == [WrapperTexts.label])
      #expect(hidden == [])
    }
  }

  extension WrapperPlayer {
    /// The document's label wherever VoiceOver finds it.
    fileprivate var spokenTexts: [String] {
      elements().compactMap { $0.accessibilityLabel() }.filter { $0 == WrapperTexts.label }
    }
  }
#endif
