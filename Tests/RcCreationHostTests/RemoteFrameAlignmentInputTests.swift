#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import RcNativePlayerUIKit
  import RcWireOperations
  import Testing

  /// The matrix's cells about input and assistive technologies.
  extension RemoteFrameAlignmentRenderTests {
    /// A point of the matrix's frame that C does not cover, in points.
    private static let emptyPartOfTheFrame = CGPoint(x: 10, y: 30)
    private static let pointOnTheChild = CGPoint(x: 80, y: 30)

    @Test func f3ATapAfterTheFrameRunsOnItsEmptyPart() throws {
      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame) {
        child.frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }

      #expect(receivers > 0)
    }

    @Test func f7ALabelAfterTheFrameIsOnOneElement() throws {
      let document = remoteDocument {
        child.frame(width: 100, height: 60, alignment: .trailing).accessibilityLabel("Framed")
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      func labels(_ node: NativeSwiftNodeSnapshot) -> [String] {
        (node.accessibility?.contentDescription.map { [$0] } ?? [])
          + node.children.flatMap(labels)
      }

      let found = labels(try session.snapshot().root)

      #expect(found == ["Framed"])
    }

    /// The player's elements for `view` in the matrix's frame, with `alignment:` and without,
    /// with `modifiers` applied outside the frame.
    private func elements<Content: RemoteView, Modified: RemoteView>(
      of view: Content,
      _ modifiers: (RemoteModifiedContent<Content>) -> Modified
    ) throws -> (aligned: [LivePlayer.Element], unaligned: [LivePlayer.Element]) {
      func pressed(_ framed: RemoteModifiedContent<Content>) throws -> [LivePlayer.Element] {
        let player = try LivePlayer { modifiers(framed) }
        defer { player.close() }
        return player.pressedElements()
      }
      return (
        try pressed(view.frame(width: 100, alignment: .trailing)),
        try pressed(view.frame(width: 100))
      )
    }

    private var deleteButton: RemoteButton<RemoteText> {
      RemoteButton("Delete", action: .host(id: 1))
    }

    private func actingButton(_ label: String) -> LivePlayer.Element {
      LivePlayer.Element(role: NSAccessibility.Role.button.rawValue, label: label, events: [1])
    }

    @Test func f7ALabelAfterAFramedButtonNamesTheButton() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityLabel("Remove") }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
      withKnownIssue("The player adds a button's text to its label, with any frame or none") {
        #expect(found.aligned == [actingButton("Remove")])
      }
    }

    @Test func f7AValueAndARoleAfterAFramedButtonAreTheButtons() throws {
      let found = try elements(of: deleteButton) {
        $0.accessibilityValue("off").accessibilityRole(.toggle)
      }

      #expect(found.aligned.map(\.stateValue) == ["off"])
      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AFramedButtonWithIgnoredChildrenStillActs() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityElement(children: .ignore) }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7ATapAndALabelAfterAFrameAreOneElementThatActs() throws {
      let found = try elements(of: RemoteText("Delete")) {
        $0.onTapGesture(.host(id: 1)).accessibilityLabel("Remove")
      }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    /// One cell: what describes the view and the tap, each before or after the frame, and whether
    /// a background makes the whole frame act.
    struct SemanticsCell: CustomTestStringConvertible {
      enum Side: CaseIterable { case before, after }
      enum Described: CaseIterable { case label, value, role, children }

      let described: Described
      let describedSide: Side
      let tapSide: Side
      let isPainted: Bool

      var testDescription: String {
        "\(described) \(describedSide), tap \(tapSide), \(isPainted ? "painted" : "bare")"
      }

      static let all = Described.allCases.flatMap { described in
        Side.allCases.flatMap { describedSide in
          Side.allCases.flatMap { tapSide in
            [false, true].map { isPainted in
              SemanticsCell(
                described: described, describedSide: describedSide, tapSide: tapSide,
                isPainted: isPainted)
            }
          }
        }
      }

      @RemoteViewBuilder func describe(_ view: some RemoteView, on side: Side) -> some RemoteView {
        if side == describedSide {
          switch described {
          case .label: view.accessibilityLabel("Close")
          case .value: view.accessibilityValue("on")
          case .role: view.accessibilityRole(.toggle)
          case .children: view.accessibilityElement(children: .ignore)
          }
        } else {
          view
        }
      }
    }

    /// SwiftUI's frame is layout only: on either side of it, one element acts and is described.
    @Test(arguments: SemanticsCell.all)
    func f7TheElementThatActsIsTheOneDescribed(cell: SemanticsCell) throws {
      func elements(alignment: RemoteAlignment?) throws -> [LivePlayer.Element] {
        let player = try LivePlayer {
          RemoteZStack { sceneOf(cell, alignment: alignment) }
        }
        defer { player.close() }
        return player.pressedElements()
      }

      let aligned = try elements(alignment: .trailing)
      let plain = try elements(alignment: nil)

      #expect(aligned.map(\.acts) == [true])
      #expect(aligned.map(\.role) == plain.map(\.role))
      #expect(aligned.map(\.stateValue) == plain.map(\.stateValue))
      if cell.described == .label { #expect(aligned.allSatisfy { $0.label.hasPrefix("Close") }) }
      if cell.described == .value { #expect(aligned.map(\.stateValue) == ["on"]) }
    }

    @RemoteViewBuilder private func sceneOf(
      _ cell: SemanticsCell, alignment: RemoteAlignment?
    ) -> some RemoteView {
      let text = cell.describe(RemoteText("X"), on: .before)
      if cell.tapSide == .before {
        cell.describe(
          painted(framed(text.onTapGesture(.host(id: 1)), alignment), cell.isPainted), on: .after)
      } else {
        cell.describe(
          painted(framed(text, alignment), cell.isPainted).onTapGesture(.host(id: 1)), on: .after)
      }
    }

    @RemoteViewBuilder private func framed(
      _ view: some RemoteView, _ alignment: RemoteAlignment?
    ) -> some RemoteView {
      if let alignment {
        view.frame(width: 100, alignment: alignment)
      } else {
        view.frame(width: 100)
      }
    }

    @RemoteViewBuilder private func painted(_ view: some RemoteView, _ isPainted: Bool)
      -> some RemoteView
    {
      if isPainted { view.background(Paint.blue.remote) } else { view }
    }

    /// What the view says before the frame, with the tap after it: one element, as with no box.
    @Test func f7AValueAndARoleBeforeATappedFrameAreTheActingElements() throws {
      let toggle = RemoteText("Sound").accessibilityValue("on").accessibilityRole(.toggle)

      let found = try elements(of: toggle) { $0.onTapGesture(.host(id: 1)) }

      #expect(found.aligned.map(\.acts) == [true])
      #expect(found.aligned.map(\.stateValue) == ["on"])
      #expect(found.aligned.map(\.role) == found.unaligned.map(\.role))
    }

    @Test func f7ALabelBeforeATappedFrameIsReadOnce() throws {
      let found = try elements(of: RemoteText("X").accessibilityLabel("Close")) {
        $0.onTapGesture(.host(id: 1))
      }

      #expect(found.aligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7TwoTapsBothRunAsWithAnUnalignedFrame() throws {
      let inner = RemoteText("X").onTapGesture(.host(id: 1)).accessibilityLabel("Close")

      let found = try elements(of: inner) {
        $0.onTapGesture(.host(id: 2)).accessibilityLabel("Row")
      }

      #expect(Set(found.aligned.flatMap(\.events)) == [1, 2])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AFramedToggleUnderATapKeepsItsRoleValueAndAction() throws {
      let toggle = deleteButton.accessibilityValue("on").accessibilityRole(.toggle)

      let found = try elements(of: toggle) { $0.onTapGesture(.host(id: 2)) }

      #expect(found.aligned.contains { $0.stateValue == "on" && $0.acts })
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AHiddenChildOfATappedFrameStaysUnread() throws {
      let view = RemoteZStack { RemoteText("X").accessibilityLabel("Detail") }
        .accessibilityElement(children: .ignore).accessibilityLabel("Public")

      let found = try elements(of: view) { $0.onTapGesture(.host(id: 1)) }

      #expect(found.aligned == found.unaligned)
    }

    /// A click in SwiftUI on a hidden view in a frame runs nothing, on the view or beside it.
    @Test(arguments: [RemoteVisibility.invisible, .gone])
    func f7AHiddenViewInATappedFrameIsNeitherReadNorTapped(visibility: RemoteVisibility) throws {
      func scene() -> some RemoteView {
        child.accessibilityLabel("Close").visibility(visibility)
          .frame(width: 100, height: 60, alignment: .trailing)
          .onTapGesture(.host(id: 1))
      }
      let player = try LivePlayer(scene)
      defer { player.close() }

      #expect(player.pressedElements() == [])
      #expect(try tapReceivers(at: Self.pointOnTheChild, scene) == 0)
    }

    /// SwiftUI taps what is painted: a frame alone paints nothing.
    @Test func f3ATapAfterABareFrameRunsOnlyOnTheView() throws {
      func scene() -> some RemoteView {
        child.frame(width: 100, height: 60, alignment: .trailing).onTapGesture(.host(id: 1))
      }

      #expect(try tapReceivers(at: Self.pointOnTheChild, scene) > 0)
      #expect(try tapReceivers(at: Self.emptyPartOfTheFrame, scene) == 0)
    }

    @Test func f3ATapUnderTheFramesBackgroundRunsOnlyOnTheView() throws {
      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame) {
        child.frame(width: 100, height: 60, alignment: .trailing)
          .onTapGesture(.host(id: 1))
          .background(Paint.blue.remote)
      }

      #expect(receivers == 0)
    }

    @Test func f3AHiddenViewOnAPaintedFrameLeavesTheFrameTapped() throws {
      let receivers = try tapReceivers(at: Self.pointOnTheChild) {
        child.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }

      #expect(receivers > 0)
    }

    /// The first tap is under the background, so only the second one acts on it.
    @Test(arguments: [RemoteVisibility.visible, .invisible])
    func f3TapsOnBothSidesOfABackgroundActOnWhatEachCovers(visibility: RemoteVisibility) throws {
      func scene() -> some RemoteView {
        child.visibility(visibility).accessibilityLabel("Inner")
          .frame(width: 100, height: 60, alignment: .trailing)
          .onTapGesture(.host(id: 1))
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 2))
          .accessibilityLabel("Row")
      }
      let player = try LivePlayer(scene)
      defer { player.close() }

      let found = player.pressedElements()

      let row = found.filter { $0.label.hasPrefix("Row") }
      let inner = found.filter { $0.label.hasPrefix("Inner") }
      #expect(row.map(\.events) == [[2]])
      #expect(inner.map(\.events) == (visibility == .visible ? [[1]] : []))
      #expect(try tapReceivers(at: Self.emptyPartOfTheFrame, scene) == 1)
    }

    @Test func f7AButtonInATappedPaintedFrameKeepsItsRoleAndAction() throws {
      let player = try LivePlayer {
        deleteButton.accessibilityValue("on").accessibilityRole(.toggle)
          .frame(width: 100, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 2))
          .accessibilityLabel("Row")
      }
      defer { player.close() }

      let found = player.pressedElements()

      let button = found.filter { $0.events == [1] }
      #expect(button.map(\.stateValue) == ["on"])
      #expect(button.map(\.role) == [NSAccessibility.Role.checkBox.rawValue])
      #expect(found.contains { $0.label.hasPrefix("Row") && $0.events == [2] })
    }

    /// The button takes its whole label; a gesture inside the label still acts on what it covers.
    @Test func f3AGestureInsideAButtonsLabelStaysOnTheHiddenView() throws {
      let player = try LivePlayer {
        RemoteButton(action: .host(id: 2)) {
          child.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
            .onTapGesture(.host(id: 1))
            .background(Paint.blue.remote)
        }
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.events) == [[2]])
    }

    @Test func f7AButtonAroundAHiddenLabelIsStillWrittenAsAButton() throws {
      let document = remoteDocument {
        RemoteButton(action: .host(id: 1)) {
          child.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
        }
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

      let found = described(try session.snapshot().root)

      #expect(found.map(\.isClickable) == [true])
      #expect(found.map(\.accessibility?.role) == [Int(CoreSemantics.roleButton)])
    }

    /// Read from SwiftUI's accessibility tree: "Row" with the frame's value, without the view's.
    @Test func f7AButtonReadsTheValueOfItsLabelsFrameAndNotOfAHiddenViewInIt() throws {
      func value(onTheView: Bool) throws -> [LivePlayer.Element] {
        let player = try LivePlayer {
          RemoteButton(action: .host(id: 1)) {
            if onTheView {
              child.accessibilityValue("on").visibility(.invisible)
                .frame(width: 100, height: 60, alignment: .trailing)
            } else {
              child.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
                .accessibilityValue("on")
            }
          }
          .accessibilityLabel("Row")
        }
        defer { player.close() }
        return player.pressedElements()
      }

      let onTheView = try value(onTheView: true)
      let onTheFrame = try value(onTheView: false)

      #expect(onTheView == [actingButton("Row")])
      #expect(onTheFrame.map(\.stateValue) == ["on"])
      #expect(onTheFrame.map(\.label) == ["Row"])
    }

    @Test func f7AButtonKeepsItsRoleOverAGestureInItsLabel() throws {
      let document = remoteDocument {
        RemoteButton(action: .host(id: 2)) {
          child.frame(width: 100, height: 60, alignment: .trailing).onTapGesture(.host(id: 1))
        }
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

      let clickable = clickable(try session.snapshot().root)

      // The button's box, then the view with the gesture.
      #expect(
        clickable.map { $0.accessibility?.role } == [Int(CoreSemantics.roleButton), nil])
    }

    @Test func f3AButtonOnATappedBackgroundKeepsItsTapOnItsWholeLabel() throws {
      let document = remoteDocument {
        RemoteButton(action: .host(id: 1)) {
          child.frame(width: 100, height: 60, alignment: .trailing)
        }
        .background(Paint.blue.remote).onTapGesture(.host(id: 2))
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

      let clickable = clickable(try session.snapshot().root)

      #expect(clickable.map { $0.accessibility?.role } == [Int(CoreSemantics.roleButton)])
    }

    private func clickable(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      (node.isClickable ? [node] : []) + node.children.flatMap(clickable)
    }

    private func described(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      (node.accessibility == nil ? [] : [node]) + node.children.flatMap(described)
    }

    @Test func f7ALabelInsideAButtonsLabelNamesTheButton() throws {
      let player = try LivePlayer {
        RemoteButton(action: .host(id: 1)) {
          child.frame(width: 100, height: 60, alignment: .trailing).accessibilityLabel("Close")
        }
      }
      defer { player.close() }

      #expect(player.pressedElements() == [actingButton("Close")])
    }

    @Test func f3ATapBetweenTwoBackgroundsActsOnTheInnerOne() throws {
      let player = try LivePlayer {
        child.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
          .background(Paint.red.remote)
          .onTapGesture(.host(id: 2))
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map { Set($0.events) } == [[1, 2]])
    }

    /// AndroidX skips an invisible component (CoreDocumentAccessibility.java:252).
    @Test(arguments: [false, true])
    func f7AHiddenViewInATappedPaintedFrameIsNotRead(isDecidedByTheHost: Bool) throws {
      let hidden = RemoteVariable<RemoteVisibility>("shown", default: .invisible)
      let described = child.accessibilityLabel("Close").accessibilityValue("on")
      let player = try LivePlayer {
        RemoteZStack {
          if isDecidedByTheHost {
            tappedPaintedFrame(described.visibility(hidden))
          } else {
            tappedPaintedFrame(described.visibility(.invisible))
          }
        }
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.events) == [[1]])
      #expect(found.map(\.label) == [""])
      #expect(found.map(\.stateValue) == [nil])
    }

    /// SwiftUI reads "Row" here: the frame is described, and only its view is hidden.
    @Test(arguments: [RemoteVisibility.invisible, .visible])
    func f7WhatDescribesTheFrameIsReadWhateverItsViewShows(visibility: RemoteVisibility) throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: visibility)
      let player = try LivePlayer {
        child.visibility(shown).frame(width: 100, height: 60, alignment: .trailing)
          .accessibilityLabel("Row").accessibilityValue("on").accessibilityRole(.toggle)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.events) == [[1]])
      #expect(found.map(\.label) == ["Row"])
      #expect(found.map(\.stateValue) == ["on"])
      #expect(found.map(\.role) == [NSAccessibility.Role.checkBox.rawValue])
    }

    @Test func f7ALabelOnABareFrameNamesTheTappedViewInItThatMayHide() throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: .visible)
      let player = try LivePlayer {
        child.visibility(shown).frame(width: 100, height: 60, alignment: .trailing)
          .onTapGesture(.host(id: 1)).accessibilityLabel("Row")
      }
      defer { player.close() }

      #expect(player.pressedElements() == [actingButton("Row")])
    }

    @Test func f7AViewThatMayHideStillIgnoresItsChildrenInALabelledFrame() throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: .visible)
      let player = try LivePlayer {
        RemoteZStack { RemoteText("X").accessibilityLabel("Detail") }
          .accessibilityElement(children: .ignore).visibility(shown)
          .frame(width: 100, height: 60, alignment: .trailing)
          .accessibilityLabel("Row").background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }
      defer { player.close() }

      #expect(player.pressedElements() == [actingButton("Row")])
    }

    /// SwiftUI's accessibility tree: "Inbox" with the value "3 unread", none while it is hidden.
    @Test(arguments: [RemoteVisibility.invisible, .visible])
    func f7ALabelledButtonReadsTheValueOfAViewThatMayHideWhileItShows(
      visibility: RemoteVisibility
    ) throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: visibility)
      let player = try LivePlayer {
        RemoteButton(action: .host(id: 1)) {
          child.accessibilityValue("3 unread").visibility(shown)
            .frame(width: 100, height: 60, alignment: .trailing)
        }
        .accessibilityLabel("Inbox")
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.label) == ["Inbox"])
      #expect(found.map(\.stateValue) == [visibility == .visible ? "3 unread" : nil])
      #expect(found.map(\.events) == [[1]])
    }

    /// Where a view that may hide has a tap of its own.
    enum HiddenTap: CaseIterable { case onTheFrame, onTheView }

    /// SwiftUI's accessibility tree: a button "Close", though the view in its label is hidden.
    @Test(arguments: HiddenTap.allCases)
    func f7AButtonKeepsTheLabelOfItsFrameWhenATappedViewInItIsHidden(tap: HiddenTap) throws {
      let player = try LivePlayer {
        RemoteButton(action: .host(id: 2)) {
          Self.frameOfAHiddenView(tap: tap).accessibilityLabel("Close")
        }
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.label) == ["Close"])
      #expect(found.map(\.events) == [[2]])
    }

    /// SwiftUI's accessibility tree: "Row", with the value and role of the frame.
    @Test(arguments: HiddenTap.allCases)
    func f7ATappedFrameKeepsItsDescriptionWhenATappedViewInItIsHidden(tap: HiddenTap) throws {
      let player = try LivePlayer {
        Self.frameOfAHiddenView(tap: tap)
          .accessibilityLabel("Row").accessibilityValue("on").accessibilityRole(.toggle)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 2))
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.label) == ["Row"])
      #expect(found.map(\.stateValue) == ["on"])
      #expect(found.map(\.role) == [NSAccessibility.Role.checkBox.rawValue])
      #expect(found.map(\.events) == [[2]])
    }

    @RemoteViewBuilder
    private static func frameOfAHiddenView(tap: HiddenTap) -> some RemoteView {
      let view = Paint.red.remote.frame(width: 20, height: 20)
      switch tap {
      case .onTheFrame:
        view.visibility(.invisible).frame(width: 100, height: 60, alignment: .trailing)
          .onTapGesture(.host(id: 1))
      case .onTheView:
        view.onTapGesture(.host(id: 1)).visibility(.invisible)
          .frame(width: 100, height: 60, alignment: .trailing)
      }
    }

    /// One element, described from outside, however the view's visibility is given.
    @Test(arguments: [RemoteVisibility.invisible, .visible])
    func f7WhatDescribesTheFrameWinsOverItsViewsOwn(visibility: RemoteVisibility) throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: visibility)
      let player = try LivePlayer {
        child.accessibilityLabel("Inner").accessibilityValue("off").accessibilityRole(.image)
          .visibility(shown)
          .frame(width: 100, height: 60, alignment: .trailing)
          .accessibilityLabel("Row").accessibilityValue("on").accessibilityRole(.toggle)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }
      defer { player.close() }

      let found = player.pressedElements()

      #expect(found.map(\.label) == ["Row"])
      #expect(found.map(\.stateValue) == ["on"])
      #expect(found.map(\.events) == [[1]])
    }

    @Test(arguments: [RemoteVisibility.invisible, .visible])
    func f7AViewInAnUnlabelledFrameIsReadWhileItShows(visibility: RemoteVisibility) throws {
      let shown = RemoteVariable<RemoteVisibility>("shown", default: visibility)
      let player = try LivePlayer {
        child.accessibilityLabel("Inner").visibility(shown)
          .frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }
      defer { player.close() }

      let labels = player.pressedElements().map(\.label)

      #expect(labels.contains("Inner") == (visibility == .visible))
    }

    @Test func f7TheOutermostLabelOfAPaintedFrameWins() throws {
      let found = try elements(of: RemoteText("X").accessibilityLabel("Inner")) {
        $0.accessibilityLabel("Middle").background(Paint.blue.remote)
          .onTapGesture(.host(id: 1)).accessibilityLabel("Outer")
      }

      #expect(found.aligned == [actingButton("Outer")])
    }

    private func tappedPaintedFrame(_ view: some RemoteView) -> some RemoteView {
      view.frame(width: 100, height: 60, alignment: .trailing)
        .background(Paint.blue.remote)
        .onTapGesture(.host(id: 1))
    }

    /// SwiftUI's default button takes a press anywhere in its label's frame.
    @Test func f3AButtonRunsOnTheEmptyPartOfItsLabelsFrame() throws {
      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame) {
        RemoteButton(action: .host(id: 1)) {
          child.frame(width: 100, height: 60, alignment: .trailing)
        }
      }

      #expect(receivers > 0)
    }

    @Test func f8ATapBeforeTheFrameDoesNotRunOnItsEmptyPart() throws {
      func content() -> some RemoteView {
        child.onTapGesture(.host(id: 1)).frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
      }
      #expect(try tapReceivers(at: Self.pointOnTheChild, content) > 0)

      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame, content)

      #expect(receivers == 0)
    }

    /// The click recognizers that attempt a press at `point`, as `NativeNestedClickTests` asks
    /// them: a window that is not on screen recognizes no gestures.
    private func tapReceivers(
      at point: CGPoint, @RemoteViewBuilder _ content: () -> some RemoteView
    ) throws -> Int {
      let live = try LivePlayer(content)
      defer { live.close() }
      let player = live.view
      let window = live.window
      let inPlayer = CGPoint(
        x: point.x * FrameCanvas.pixelsPerPoint, y: point.y * FrameCanvas.pixelsPerPoint)
      let press = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: player.convert(inPlayer, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      let hit = try #require(player.hitTest(player.convert(inPlayer, to: player.superview)))
      return sequence(first: hit, next: \.superview).prefix { $0 !== player }
        .flatMap { view in
          view.gestureRecognizers.filter { recognizer in
            recognizer is NSClickGestureRecognizer
              && recognizer.delegate?.gestureRecognizer?(
                recognizer, shouldAttemptToRecognizeWith: press) ?? true
          }
        }
        .count
    }
  }
#endif
