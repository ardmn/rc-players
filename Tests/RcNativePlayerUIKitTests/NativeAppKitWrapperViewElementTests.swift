#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = WrapperScene

  /// What a user keeps hold of: scroll position, field, marquee and accessibility elements.
  extension NativeAppKitWrapperViewBehaviourTests {
    /// An unshown AppKit view takes no drag, so the replay scrolls it. The variable
    /// keeps the dragged distance; the picture stops at the end of what is left
    /// (`ScrollModifierOperation.java`, `paint`).
    @Test(
      arguments: Scene.measureVersions,
      [ScrolledRow(side: 60, shownOffset: 30), ScrolledRow(side: 50, shownOffset: 20)])
    func aScrolledRowKeepsItsPositionWhenItsLastChildIsGone(
      measureVersion: Int, row: ScrolledRow
    ) throws {
      let hidden = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, side: row.side), Scene.box(Scene.second, .blue, side: row.side),
          Scene.box(Scene.third, .green, side: row.side, [hidden]),
        ])
      ]
      let (write, back) = Scene.hiding
      let document = Scene.document(
        [Scene.parentNode(.row, [.horizontalScroll], items)], write: write, back: back,
        measureVersion: measureVersion)
      let hidesTheThird = WrapperReplay.pressStep(
        at: Scene.toggleMiddle, seconds: ScrolledRow.pressedAt)
      let showsTheThird = WrapperReplay.pressStep(
        at: Scene.restoreMiddle, seconds: ScrolledRow.restoredAt)
      let captured = 1.0

      let scrolled = try WrapperReplay(document, steps: ScrolledRow.drag, timeSeconds: captured)
      let shortened = try WrapperReplay(
        document, steps: ScrolledRow.drag + [hidesTheThird], timeSeconds: captured)
      let kept = try WrapperReplay(
        document.withEveryWrapperKept, steps: ScrolledRow.drag + [hidesTheThird],
        timeSeconds: captured)
      let restored = try WrapperReplay(
        document, steps: ScrolledRow.drag + [hidesTheThird, showsTheThird], timeSeconds: captured)

      #expect(scrolled.integer(WrapperVariables.firstVisibility) == NativeSwiftVisibility.visible)
      #expect(scrolled.scrollPosition == ScrolledRow.dragged)
      withKnownIssue("a replayed picture does not follow the scroll position, wrapped or not") {
        #expect(
          scrolled.picture.bounds(of: .red)?.width
            == CGFloat(row.side) - CGFloat(ScrolledRow.dragged))
      }
      withKnownIssue("a replayed picture does not follow the scroll position, wrapped or not") {
        #expect(
          shortened.picture.bounds(of: .red)?.width == CGFloat(row.side - row.shownOffset))
      }
      // Today both pictures show the whole first child.
      #expect(scrolled.picture.bounds(of: .red)?.width == CGFloat(row.side))
      #expect(shortened.picture.bounds(of: .red)?.width == CGFloat(row.side))
      #expect(scrolled.components[Scene.third]?.isGone == false)
      #expect(shortened.components[Scene.third]?.isGone == true)
      #expect(restored.components[Scene.third]?.isGone == false)
      #expect(restored.scrollPosition == ScrolledRow.dragged)
      #expect(shortened.components == kept.components)
      #expect(shortened.scrollPosition == ScrolledRow.dragged)
      #expect(kept.scrollPosition == shortened.scrollPosition)
      #expect(kept.picture.bounds(of: .red) == shortened.picture.bounds(of: .red))
    }

    /// A row of three children `side` wide, dragged and then without its last child.
    struct ScrolledRow {
      static let dragged = 30.0
      static let pressedAt = 0.3  // lint-ok: R13 seconds, after the drag
      static let restoredAt = 0.4  // lint-ok: R13 seconds, after the press that hides
      static var drag: [[String: Any]] {
        let (startX, y) = (60.0, 20.0)  // lint-ok: R13 a point inside the row
        let (movedAt, liftedAt) = (0.1, 0.2)  // lint-ok: R13 seconds, in order
        return [
          ["kind": "touch_down", "x": startX, "y": y, "at": 0],
          ["kind": "touch_drag", "x": startX - dragged, "y": y, "at": movedAt],
          ["kind": "touch_up", "x": startX - dragged, "y": y, "at": liftedAt],
        ]
      }

      let side: Float
      /// How far two children of this side can still be scrolled, up to the dragged distance.
      let shownOffset: Float
    }

    @Test func aFieldBeingEditedKeepsFocusAndTextWhenASiblingComesAndGoes() throws {
      let sibling = Scene.box(
        Scene.second, .blue, [.visibility(variable: WrapperVariables.firstVisibility)])
      let field = WrapperItem.node(
        .textInput, componentID: Scene.first,
        [.size(width: Scene.parentSide, height: Scene.childSide)])
      let (write, back) = Scene.hiding
      let player = try WrapperPlayer(
        Scene.document(
          [Scene.parentNode(.column, [], [Scene.wrapped([field, sibling])])], write: write,
          back: back))
      func visibleField(in view: NSView) -> NSTextField? {
        if view.isHidden { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { visibleField(in: $0) }.first
      }
      let input = try #require(player.view.componentView(withID: Scene.first).flatMap(visibleField))
      let window = try #require(player.window)
      #expect(window.makeFirstResponder(input))
      let editor = try #require(window.firstResponder as? NSTextView)
      editor.insertText(WrapperTexts.typed, replacementRange: editor.selectedRange())

      try player.press(component: Scene.toggle)
      let hiddenSibling = player.frame(of: Scene.second)
      try player.press(component: Scene.restore)

      #expect(hiddenSibling == nil)
      #expect(player.frame(of: Scene.second) != nil)
      #expect(window.firstResponder === editor)
      #expect(editor.string == WrapperTexts.typed)
    }

    /// A 50 wide marquee row and the part of its first child still in it after 0.5 and 1 second.
    struct MarqueeRow: CustomTestStringConvertible {
      static let side: Float = 50
      /// Slides the 50 that overflow there and back in 2 seconds, on a cosine
      /// (`MarqueeModifierOperation.java:177-188`).
      static let velocity: Float = 25
      static let halfway = 0.5
      static let farthest = 1.0

      static let all = [
        MarqueeRow(
          items: 2, measureVersion: NativeSwiftMeasureVersion.enforceConstraints,
          widthHalfway: side / 2, widthFarthest: 0),
        // An exact width is the whole content width there (`RowLayout.java:291-296`).
        MarqueeRow(
          items: 2, measureVersion: NativeSwiftMeasureVersion.compositional, widthHalfway: side,
          widthFarthest: side),
        MarqueeRow(
          items: 1, measureVersion: NativeSwiftMeasureVersion.enforceConstraints,
          widthHalfway: side, widthFarthest: side),
        MarqueeRow(
          items: 1, measureVersion: NativeSwiftMeasureVersion.compositional, widthHalfway: side,
          widthFarthest: side),
      ]

      let items: Int
      let measureVersion: Int
      let widthHalfway: Float
      let widthFarthest: Float

      var testDescription: String { "\(items) items, version \(measureVersion)" }

      var document: WrapperDocument {
        let children = [
          WrapperScene.box(WrapperScene.first, side: Self.side),
          WrapperScene.box(WrapperScene.second, .blue, side: Self.side),
        ]
        let row = WrapperItem.node(
          .row, componentID: WrapperScene.parent,
          [.size(width: Self.side, height: Self.side), .marquee(velocity: Self.velocity)],
          [WrapperScene.wrapped(Array(children.prefix(items)))])
        return WrapperDocument(items: [row], measureVersion: measureVersion)
      }
    }

    /// Only a row whose content is wider than it slides.
    @Test(arguments: MarqueeRow.all)
    func aMarqueeRowSlidesItsWrappedContentAsAndroidX(row: MarqueeRow) throws {
      let firstPaint = 1.0
      func widthOfTheFirstChild(after seconds: TimeInterval) throws -> CGFloat {
        let frame = try WrapperReplay(
          row.document, timeSeconds: firstPaint + seconds, firstPaintTime: firstPaint)
        return frame.picture.bounds(of: .red)?.width ?? 0
      }

      let halfway = try widthOfTheFirstChild(after: MarqueeRow.halfway)
      let farthest = try widthOfTheFirstChild(after: MarqueeRow.farthest)

      let shouldSlide = row.widthFarthest < MarqueeRow.side
      withKnownIssue("a marquee container measures its wrapper, not what the wrapper holds") {
        #expect(halfway == CGFloat(row.widthHalfway))
        #expect(farthest == CGFloat(row.widthFarthest))
      } when: {
        shouldSlide
      }
      if shouldSlide {
        let unmoved = CGFloat(MarqueeRow.side)
        #expect([halfway, farthest] == [unmoved, unmoved], "the player does not slide it yet")
      }
    }

    @Test func anElementTakenBeforeHidingPressesTheChildShownAgain() throws {
      let child = Scene.box(
        Scene.first,
        [
          .visibility(variable: WrapperVariables.firstVisibility),
          .semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true),
        ])
      let (write, back) = Scene.hiding
      let player = try WrapperPlayer(
        Scene.document(
          [Scene.parentNode([Scene.wrapped([child])])], write: write, back: back))
      let elementBeforeHiding = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)
      try player.press(component: Scene.restore)

      #expect(elementBeforeHiding.accessibilityPerformPress())
      #expect(player.events.last == action(Scene.first))
    }

    /// A StateLayout switching branch rebuilds the whole tree.
    @Test func aStateLayoutRebuildListsTheSameElement() throws {
      let child = Scene.box(
        Scene.first, [.semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true)])
      let branches = [Scene.box(Scene.second, .blue), Scene.box(Scene.third, .green)]
      let (write, back) = Scene.switchingState
      let items = [
        Scene.parentNode([Scene.wrapped([child])]),
        .node(.state, componentID: Scene.state, [], branches),
      ]
      let player = try WrapperPlayer(Scene.document(items, write: write, back: back))
      let elementBeforeRebuild = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)

      let shown = player.elements().first { $0.accessibilityLabel() == WrapperTexts.label }
      #expect(shown === elementBeforeRebuild)
    }
  }
#endif
