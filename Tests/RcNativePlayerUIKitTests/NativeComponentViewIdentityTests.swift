#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A frame that changes only a component's helpers keeps every component view, as AndroidX
  /// keeps one `Component` per component for the whole document (Component.java).
  @MainActor @Suite struct NativeComponentViewIdentityTests {
    /// The canvas whose content draws a rectangle only inside an impulse's time window.
    static let impulseCanvasID = 2
    static let impulseCanvasLayoutContentID = 3
    static let impulseCanvasContentID = 4
    /// The tappable box beside the canvas.
    static let tappableBoxID = 10
    /// The float the box's tap writes.
    static let tappedFloatID = 600
    static let documentSide = 200
    static let boxSide: Float = 50
    /// The box's content component id: the box's id plus this.
    static let contentIDOffset = 100

    /// The impulse's window, in seconds on the animation clock: it opens at `impulseStart` and
    /// lasts `impulseDuration`.
    static let impulseStart: Float = 0.5
    static let impulseDuration: Float = 1
    /// A time before the window opens, so nothing draws.
    static let beforeTheImpulse: TimeInterval = 0
    /// A time inside the window, so its rectangle draws.
    static let insideTheImpulse: TimeInterval = 0.6
    /// A time after the window closes, so nothing draws.
    static let afterTheImpulse: TimeInterval = 2
    /// The document size limit for opening an engine directly: far above these documents.
    static let maximumDocumentBytes = 1_048_576

    /// A document whose root holds a canvas, drawing a rectangle only inside the impulse window,
    /// and a tappable box: the frames before, inside and after the window differ only in drawing.
    static func canvasWithAnImpulseAndATappableBox() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataFloat).int(tappedFloatID).float(0)
      wire.beginRoot()
      wire.u8(Op.layoutCanvas).int(impulseCanvasID).int(NativeTestWire.noAnimationID)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(documentSide / 2))
      }
      wire.u8(Op.layoutContent).int(impulseCanvasLayoutContentID)
      wire.u8(Op.layoutCanvasContent).int(impulseCanvasContentID)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      // Closes the canvas content, the layout content and the canvas.
      wire.end(3)
      tappableBox(into: wire)
      // Closes the root.
      wire.end()
      return wire.data
    }

    /// A ``boxSide`` box (``tappableBoxID``) whose tap writes 1 into ``tappedFloatID``.
    private static func tappableBox(into wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      wire.u8(Op.layoutBox).int(tappableBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(boxSide)
      }
      wire.u8(Op.modifierClick)
      wire.u8(Op.valueFloatChangeAction).int(tappedFloatID).float(1)
      wire.end()
      wire.u8(Op.layoutContent).int(tappableBoxID + contentIDOffset)
      // Closes the content and the box.
      wire.end(2)
    }

    /// Records the gestures a document view reports.
    @MainActor final class GestureLog {
      var reports: [(componentID: Int, kind: NativeSwiftGestureKind)] = []
    }

    /// Counts the times a document view reports that its accessibility elements changed.
    @MainActor final class AnnouncementLog {
      var count = 0
    }

    /// The document points a document view reported clicks at, in order.
    @MainActor final class ClickLog {
      var points: [CGPoint] = []
      /// The click-area ids a document view notified without a point, with their metadata.
      var areaActions: [AreaAction] = []
    }

    struct AreaAction: Equatable {
      let areaID: Int
      let metadata: String
    }

    /// A document view on its own engine, with the registry its updates must reuse.
    @MainActor struct EngineAndView {
      let engine: NativePlayerEngine
      let view: NativeDocumentView
      let customComponents: RemoteComposeNativeCustomComponentRegistry
      let gestures: GestureLog
      let announcements: AnnouncementLog
      let clicks: ClickLog

      /// Updates the view to the engine's frame at `timeSeconds` and lays it out.
      func update(toFrameAt timeSeconds: TimeInterval) async throws -> Bool {
        let frame = try await engine.frame(at: timeSeconds, wallClock: nil)
        let document = try NativeComponentViewIdentityTests.model(of: frame, at: timeSeconds)
        let accepted = view.update(
          document: document, resources: try resourceStore(of: document),
          customComponents: customComponents)
        view.layoutIfNeeded()
        return accepted
      }
    }

    /// Opens `data` in an engine and shows its frame at `timeSeconds` in a laid-out document view.
    static func engineAndView(
      showing data: Data = canvasWithAnImpulseAndATappableBox(),
      frameAt timeSeconds: TimeInterval,
      customComponents: RemoteComposeNativeCustomComponentRegistry = .init()
    ) async throws -> EngineAndView {
      let (engine, opened) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: maximumDocumentBytes)
      let frame =
        if timeSeconds == beforeTheImpulse { opened } else {
          try await engine.frame(at: timeSeconds, wallClock: nil)
        }
      let document = try model(of: frame, at: timeSeconds)
      let gestures = GestureLog()
      let announcements = AnnouncementLog()
      let clicks = ClickLog()
      let view = NativeDocumentView(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents, contentSizing: .fitDocument,
        onGesture: { [gestures] componentID, kind, _ in
          gestures.reports.append((componentID, kind))
        },
        onClickArea: { [clicks] x, y in
          clicks.points.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
        },
        onClickAreaAction: { [clicks] areaID, metadata in
          clicks.areaActions.append(AreaAction(areaID: areaID, metadata: metadata))
        },
        onCustomReturn: { _, _, _ in }, onScrollLayout: { _ in true },
        onAccessibilityElementsChange: { [announcements] in announcements.count += 1 })
      view.frame = CGRect(x: 0, y: 0, width: documentSide, height: documentSide)
      view.layoutIfNeeded()
      return EngineAndView(
        engine: engine, view: view, customComponents: customComponents, gestures: gestures,
        announcements: announcements, clicks: clicks)
    }

    static func model(of frame: NativePlayerEngine.Frame, at timeSeconds: TimeInterval) throws
      -> NativeDocument
    {
      try NativeDocument(frame: frame, timeSeconds: timeSeconds, limits: .init())
    }

    /// Every component view under `view`, depth first, keyed by its accessibility identifier.
    static func componentViews(in view: UIView) throws -> [String: ObjectIdentifier] {
      let views = componentViewList(in: view)
      let identifiers = views.compactMap(\.accessibilityIdentifier)
      try #require(
        identifiers.count == views.count && Set(identifiers).count == views.count,
        "component views without a unique identifier: \(identifiers)")
      return Dictionary(
        uniqueKeysWithValues: views.map { ($0.accessibilityIdentifier ?? "", ObjectIdentifier($0)) }
      )
    }

    static func componentViewList(in view: UIView) -> [NativeComponentView] {
      view.subviews.flatMap { subview in
        ((subview as? NativeComponentView).map { [$0] } ?? []) + componentViewList(in: subview)
      }
    }

    /// The canvas views drawing directly in some component view under `view`.
    static func canvasCount(in view: UIView) -> Int {
      componentViewList(in: view).map { component in
        component.subviews.filter { $0 is NativeCanvasView }.count
      }.reduce(0, +)
    }

    static func componentView(_ componentID: Int, in view: UIView) throws -> NativeComponentView {
      try #require(
        componentViewList(in: view).first?.descendant(withID: componentID),
        "no view for component \(componentID)")
    }

    // MARK: - Identity across frames whose drawing differs

    @Test func everyComponentViewSurvivesAFrameWhoseDrawingAppears() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)
      try #require(Self.canvasCount(in: shown.view) == 0, "the frame before the impulse draws")
      let viewsBefore = try Self.componentViews(in: shown.view)

      let accepted = try await shown.update(toFrameAt: Self.insideTheImpulse)

      try #require(
        Self.canvasCount(in: shown.view) > 0, "the frame inside the impulse draws nothing")
      #expect(accepted, "the update of a frame that only adds drawing was refused")
      #expect(try Self.componentViews(in: shown.view) == viewsBefore)
    }

    @Test func everyComponentViewSurvivesAFrameWhoseDrawingDisappears() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.insideTheImpulse)
      try #require(
        Self.canvasCount(in: shown.view) > 0, "the frame inside the impulse draws nothing")
      let viewsBefore = try Self.componentViews(in: shown.view)

      let accepted = try await shown.update(toFrameAt: Self.afterTheImpulse)

      #expect(accepted, "the update of a frame that only removes drawing was refused")
      #expect(try Self.componentViews(in: shown.view) == viewsBefore)
    }

    @Test func aFrameThatOnlyChangesDrawingAnnouncesNothing() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)

      let announcedWhenShown = shown.announcements.count

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      _ = try await shown.update(toFrameAt: Self.afterTheImpulse)

      #expect(
        shown.announcements.count == announcedWhenShown,
        "VoiceOver was told a drawing-only frame changed")
    }

    /// The document-level click area beside the impulse canvas, and its description.
    static let clickAreaID = 70
    static let clickAreaLabelID = 71
    static let clickAreaLabel = "Door"
    /// The click area's square, `[left, top, right, bottom]`, clear of the impulse rectangle.
    static let clickAreaRect: [Float] = [150, 150, 170, 170]
    /// `ClickArea`'s metadata text id when there is none.
    static let noClickAreaMetadataID = 0

    /// The document-level click area a test document declares.
    enum ClickArea {
      case none
      /// At `clickAreaRect`.
      case fixed
      /// At `clickAreaRect` with the animation time as its left edge, so it moves every frame.
      case leftEdgeAtTheAnimationTime
    }

    /// A root holding the impulse canvas, with `clickArea`.
    static func canvasWithAnImpulse(clickArea: ClickArea) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(clickAreaLabelID).utf8(clickAreaLabel)
      switch clickArea {
      case .none:
        break
      case .fixed:
        wire.u8(Op.clickArea).int(clickAreaID).int(clickAreaLabelID)
        for edge in clickAreaRect { wire.float(edge) }
        wire.int(noClickAreaMetadataID)
      case .leftEdgeAtTheAnimationTime:
        wire.u8(Op.clickArea).int(clickAreaID).int(clickAreaLabelID)
        wire.int(NativeTestWire.reference(NativeSwiftSystemVariables.animationTime))
        for edge in clickAreaRect.dropFirst() { wire.float(edge) }
        wire.int(noClickAreaMetadataID)
      }
      wire.beginRoot()
      wire.beginCanvas(
        id: impulseCanvasID, side: Float(documentSide / 2), contentID: impulseCanvasContentID)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      // Closes the canvas content, the canvas and the root.
      wire.end(3)
      return wire.data
    }

    /// The click-area element `view` lists to VoiceOver.
    static func clickAreaElement(in view: NativeDocumentView) throws -> NSObject {
      try #require(
        (view.accessibilityElements ?? []).lazy.compactMap { $0 as? NSObject }
          .first { $0.accessibilityLabel == clickAreaLabel })
    }

    @Test func aClickAreaKeepsItsElementThroughDrawingOnlyFrames() async throws {
      let shown = try await Self.engineAndView(
        showing: Self.canvasWithAnImpulse(clickArea: .fixed), frameAt: Self.beforeTheImpulse)
      let element = try Self.clickAreaElement(in: shown.view)
      let announcedWhenShown = shown.announcements.count

      var elements: [NSObject] = []
      for time in [Self.insideTheImpulse, Self.afterTheImpulse] {
        try #require(try await shown.update(toFrameAt: time))
        elements.append(try Self.clickAreaElement(in: shown.view))
      }

      #expect(elements.allSatisfy { $0 === element }, "a drawing-only frame replaced the element")
      #expect(shown.announcements.count == announcedWhenShown)
    }

    @Test func aClickAreaThatMovesInAFrameThatDrawsKeepsItsElementAndClicksWhereItIsNow()
      async throws
    {
      let shown = try await Self.engineAndView(
        showing: Self.canvasWithAnImpulse(clickArea: .leftEdgeAtTheAnimationTime),
        frameAt: Self.beforeTheImpulse)
      let element = try Self.clickAreaElement(in: shown.view)
      let announcedWhenShown = shown.announcements.count

      try #require(try await shown.update(toFrameAt: Self.insideTheImpulse))
      try #require(
        Self.canvasCount(in: shown.view) > 0, "the frame inside the impulse draws nothing")
      let elementAfter = try Self.clickAreaElement(in: shown.view)
      let activated = elementAfter.accessibilityActivate()

      #expect(elementAfter === element, "the moved area's element was replaced")
      #expect(shown.announcements.count == announcedWhenShown)
      #expect(activated)
      let edges = Self.clickAreaRect
      let (top, right, bottom) = (edges[1], edges[2], edges[3])
      // The wire carries the animation time as a Float.
      let movedCentre = CGPoint(
        x: CGFloat((Float(Self.insideTheImpulse) + right) / 2), y: CGFloat((top + bottom) / 2))
      #expect(shown.clicks.points == [movedCentre])
    }

    @Test(arguments: [(ClickArea.none, ClickArea.fixed), (ClickArea.fixed, ClickArea.none)])
    func aClickAreaThatAppearsOrGoesInAnUpdateTellsVoiceOver(
      before: ClickArea, after: ClickArea
    ) async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let announcements = AnnouncementLog()
      let view = try await Self.documentView(
        showing: Self.canvasWithAnImpulse(clickArea: before), customComponents: registry,
        announcements: announcements)
      let announcedWhenShown = announcements.count

      let accepted = try await Self.update(
        view, toBytes: Self.canvasWithAnImpulse(clickArea: after), customComponents: registry)

      #expect(accepted)
      #expect(Self.accessibilityLabels(of: view).contains(Self.clickAreaLabel) == (after == .fixed))
      #expect(announcements.count == announcedWhenShown + 1)
    }

    // MARK: - Helpers follow the frame

    @Test func theCanvasFollowsTheFrameAndStaysBelowChildComponents() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let canvasesInside = Self.canvasCount(in: shown.view)
      let helpersBelowChildren = Self.componentViewList(in: shown.view).allSatisfy { component in
        let lastCanvas = component.subviews.lastIndex { $0 is NativeCanvasView } ?? -1
        let firstChild = component.subviews.firstIndex { $0 is NativeComponentView } ?? Int.max
        return lastCanvas < firstChild
      }
      _ = try await shown.update(toFrameAt: Self.afterTheImpulse)
      let canvasesAfter = Self.canvasCount(in: shown.view)

      #expect(canvasesInside > 0, "the frame inside the impulse shows no drawing")
      #expect(helpersBelowChildren, "a canvas sits above a child component's view")
      #expect(canvasesAfter == 0, "the frame after the impulse still shows drawing")
    }

    // MARK: - Gestures

    @Test func aTappableComponentKeepsItsRecognizersAcrossADrawingChange() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)
      let boxBefore = try Self.componentView(Self.tappableBoxID, in: shown.view)
      let recognizersBefore = (boxBefore.gestureRecognizers ?? []).map(ObjectIdentifier.init)
      try #require(!recognizersBefore.isEmpty, "the tappable box has no gesture recognizer")

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let boxAfter = try Self.componentView(Self.tappableBoxID, in: shown.view)

      #expect(boxAfter === boxBefore)
      #expect((boxAfter.gestureRecognizers ?? []).map(ObjectIdentifier.init) == recognizersBefore)
      #expect((boxAfter.gestureRecognizers ?? []).allSatisfy { $0.view === boxAfter })
    }

    @Test func activatingTheTappableComponentAfterADrawingChangeReportsATap() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)
      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)

      let activated = Self.activateElement(of: Self.tappableBoxID, in: shown.view)

      #expect(activated, "the tappable box offers no accessibility activation")
      #expect(
        shown.gestures.reports.contains { $0.componentID == Self.tappableBoxID && $0.kind == .tap },
        "reported gestures: \(shown.gestures.reports)")
    }

    /// Activates the VoiceOver element of component `componentID` that the document view lists,
    /// as a VoiceOver double tap does.
    private static func activateElement(of componentID: Int, in view: NativeDocumentView) -> Bool {
      let element = (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
        .first { $0.accessibilityIdentifier?.hasSuffix("-\(componentID)") == true }
      return element?.accessibilityActivate() ?? false
    }

    // MARK: - Rejection of another tree

    @Test func anUpdateToADocumentOfAnotherTreeIsRefused() async throws {
      let shown = try await Self.engineAndView(frameAt: Self.beforeTheImpulse)
      let (_, otherFrame) = try await NativePlayerEngine.open(
        data: NativeTestDocuments.shownBox(), maximumDocumentBytes: Self.maximumDocumentBytes)
      let otherDocument = try Self.model(of: otherFrame, at: Self.beforeTheImpulse)

      let accepted = shown.view.update(
        document: otherDocument, resources: try resourceStore(of: otherDocument),
        customComponents: shown.customComponents)

      #expect(!accepted, "a document of another tree updated the view in place")
    }

    // MARK: - Player

    @Test func thePlayerKeepsItsDocumentViewAcrossFramesWhoseDrawingDiffers() async throws {
      let player = RemoteComposeNativePlayerView(
        data: Self.canvasWithAnImpulseAndATappableBox(), resourceResolver: nil, onError: { _ in })
      player.frame = CGRect(x: 0, y: 0, width: Self.documentSide, height: Self.documentSide)
      try await Self.settle(player)
      let documentViewBefore = try Self.documentView(of: player)
      let componentViewsBefore = try Self.componentViews(in: documentViewBefore)

      player.renderFrame(at: Self.insideTheImpulse)
      try await Self.settle(player)
      let documentViewInside = try Self.documentView(of: player)
      let canvasesInside = Self.canvasCount(in: documentViewInside)
      player.renderFrame(at: Self.afterTheImpulse)
      try await Self.settle(player)
      let documentViewAfter = try Self.documentView(of: player)

      try #require(canvasesInside > 0, "the player's frame inside the impulse draws nothing")
      #expect(documentViewInside === documentViewBefore)
      #expect(documentViewAfter === documentViewBefore)
      #expect(try Self.componentViews(in: documentViewAfter) == componentViewsBefore)
    }

    /// Lays `player` out until it has opened the document and has no work left.
    private static func settle(_ player: RemoteComposeNativePlayerView) async throws {
      try await waitUntil("the player settles", within: 60) {
        for subview in player.subviews { subview.setNeedsLayout() }
        player.layoutIfNeeded()
        return !player.isOpeningDocument && !player.isBusy
      }
    }

    private static func documentView(of player: RemoteComposeNativePlayerView) throws
      -> NativeDocumentView
    {
      try #require(
        player.subviews.lazy.compactMap { $0 as? NativeDocumentView }
          .first { $0.accessibilityIdentifier == "rc-native-document" },
        "the player shows no document view")
    }

    // MARK: - Frames with the same tree

    /// The text ids the same-tree documents below declare.
    static let firstConfigTextID = 40
    static let labelTextID = 50
    static let customComponentID = 3
    static let firstConfig = "identity:first"
    static let secondConfig = "identity:second"
    static let boxLabel = "Play"
    /// `ACCESSIBILITY_SEMANTICS` role byte for no role, as AndroidX's catalog writes it.
    static let noSemanticRole = 255
    /// `RcAccessibilitySemantics.MODE_SET`: the component's own semantics, not merged.
    static let semanticModeSet = 0

    /// A root holding one custom component (``customComponentID``) whose config is `config`.
    static func customComponent(config: String) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(firstConfigTextID).utf8(config)
      wire.beginRoot()
      wire.u8(Op.layoutContent).int(NativeTestWire.rootComponentID + 1)
      wire.u8(Op.layoutCustom).int(customComponentID).int(NativeTestWire.noAnimationID)
        .int(firstConfigTextID).int(0)
      // Closes the custom component, the content and the root.
      wire.end(3)
      return wire.data
    }

    /// A root holding the ``boxSide`` box ``tappableBoxID``, described as ``boxLabel`` to VoiceOver when
    /// `isDescribed`; the two variants have the same tree.
    static func box(isDescribed: Bool) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(labelTextID).utf8(boxLabel)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(tappableBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      if isDescribed {
        // Content description, role, no text, no state description, mode, enabled, not clickable.
        wire.u8(Op.accessibilitySemantics).int(labelTextID).u8(Self.noSemanticRole)
          .int(NativeTestWire.noContentDescriptionID).int(NativeTestWire.noContentDescriptionID)
          .u8(Self.semanticModeSet).u8(1).u8(0)
      }
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(boxSide)
      }
      wire.u8(Op.layoutContent).int(tappableBoxID + contentIDOffset)
      // Closes the content, the box and the root.
      wire.end(3)
      return wire.data
    }

    /// A laid-out document view showing `data`'s first frame, with its registry.
    static func documentView(
      showing data: Data,
      customComponents: RemoteComposeNativeCustomComponentRegistry = .init(),
      announcements: AnnouncementLog = AnnouncementLog(),
      clicks: ClickLog = ClickLog()
    ) async throws -> NativeDocumentView {
      let document = try await firstFrameModel(of: data)
      let view = NativeDocumentView(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents, onGesture: { _, _, _ in },
        onClickArea: { [clicks] x, y in
          clicks.points.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
        },
        onClickAreaAction: { [clicks] areaID, metadata in
          clicks.areaActions.append(AreaAction(areaID: areaID, metadata: metadata))
        },
        onCustomReturn: { _, _, _ in }, onScrollLayout: { _ in true },
        onAccessibilityElementsChange: { [announcements] in announcements.count += 1 })
      view.frame = CGRect(x: 0, y: 0, width: documentSide, height: documentSide)
      view.layoutIfNeeded()
      return view
    }

    static func firstFrameModel(of data: Data) async throws -> NativeDocument {
      let (_, frame) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: maximumDocumentBytes)
      return try model(of: frame, at: beforeTheImpulse)
    }

    /// Updates `view` in place to `data`'s first frame, standing for a later frame of the shown
    /// document with the same tree, and lays it out; returns whether it was accepted.
    static func update(
      _ view: NativeDocumentView, toBytes data: Data,
      customComponents: RemoteComposeNativeCustomComponentRegistry
    ) async throws -> Bool {
      let document = try await firstFrameModel(of: data)
      let accepted = view.update(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents)
      view.layoutIfNeeded()
      return accepted
    }

    /// The labels of the accessibility elements the document view lists.
    static func accessibilityLabels(of view: NativeDocumentView) -> [String] {
      (view.accessibilityElements ?? []).compactMap { ($0 as? NSObject)?.accessibilityLabel }
    }

    @Test func aComponentGainingSemanticsKeepsItsViewListsItsElementAndAnnouncesIt() async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let announcements = AnnouncementLog()
      let view = try await Self.documentView(
        showing: Self.box(isDescribed: false), customComponents: registry,
        announcements: announcements)
      let viewsBefore = try Self.componentViews(in: view)
      let announcedWhenShown = announcements.count

      let accepted = try await Self.update(
        view, toBytes: Self.box(isDescribed: true), customComponents: registry)

      #expect(accepted, "a same-tree document that adds semantics was refused")
      #expect(try Self.componentViews(in: view) == viewsBefore)
      #expect(Self.accessibilityLabels(of: view).contains(Self.boxLabel))
      #expect(
        announcements.count == announcedWhenShown + 1, "VoiceOver was not told an element appeared")
    }

    @Test func aComponentLosingSemanticsKeepsItsViewDropsItsElementAndAnnouncesIt() async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let announcements = AnnouncementLog()
      let view = try await Self.documentView(
        showing: Self.box(isDescribed: true), customComponents: registry,
        announcements: announcements)
      try #require(Self.accessibilityLabels(of: view).contains(Self.boxLabel))
      let viewsBefore = try Self.componentViews(in: view)
      let announcedWhenShown = announcements.count

      let accepted = try await Self.update(
        view, toBytes: Self.box(isDescribed: false), customComponents: registry)

      #expect(accepted, "a same-tree document that drops semantics was refused")
      #expect(try Self.componentViews(in: view) == viewsBefore)
      #expect(!Self.accessibilityLabels(of: view).contains(Self.boxLabel))
      #expect(
        announcements.count == announcedWhenShown + 1,
        "VoiceOver was not told an element went away")
    }

    /// A root holding the ``boxSide`` box ``tappableBoxID``, with a tap action when `isTappable`.
    static func boxOnly(isTappable: Bool) -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(NativeSwiftWireOpcode.dataFloat).int(tappedFloatID).float(0)
      wire.beginRoot()
      if isTappable {
        tappableBox(into: wire)
      } else {
        wire.box(id: tappableBoxID, size: boxSide, content: tappableBoxID + contentIDOffset)
      }
      wire.end()
      return wire.data
    }

    @Test func anUpdateToTheSameTreeWithOtherGesturesIsRefused() async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let view = try await Self.documentView(
        showing: Self.boxOnly(isTappable: false), customComponents: registry)

      let accepted = try await Self.update(
        view, toBytes: Self.boxOnly(isTappable: true), customComponents: registry)

      #expect(!accepted, "a component whose gestures changed kept its recognizers")
    }

    @Test func aCustomComponentNamingAnotherConfigIsRebuiltInsideTheSameView() async throws {
      var dismantledConfigs: [String] = []
      let registry = RemoteComposeNativeCustomComponentRegistry()
      for config in [Self.firstConfig, Self.secondConfig] {
        registry.register(
          config, makeUIView: { _ in UIView() },
          dismantleUIView: { _ in dismantledConfigs.append(config) })
      }
      let view = try await Self.documentView(
        showing: Self.customComponent(config: Self.firstConfig), customComponents: registry)
      let viewsBefore = try Self.componentViews(in: view)

      let accepted = try await Self.update(
        view, toBytes: Self.customComponent(config: Self.secondConfig),
        customComponents: registry)
      let component = try Self.componentView(Self.customComponentID, in: view)
      let shownConfigs = component.subviews.compactMap {
        ($0 as? NativeCustomComponentView)?.config
      }

      #expect(accepted, "a same-tree document naming another custom config was refused")
      #expect(try Self.componentViews(in: view) == viewsBefore)
      #expect(shownConfigs == [Self.secondConfig])
      #expect(dismantledConfigs == [Self.firstConfig])
    }

    // MARK: - One kind of helper changes, the others stay

    static let textComponentID = 20
    static let textSize: Float = 16
    /// CSS / Android font weight of regular text.
    static let normalFontWeight: Float = 400
    /// The rectangle drawn inside the impulse window, `[left, top, right, bottom]`.
    static let impulseRect: [Float] = [0, 0, 10, 10]

    /// Draws with `draw` inside the impulse window: its setup on the window's first frame, its
    /// process body on every later frame inside it.
    private static func impulse(into wire: NativeTestWire, drawing draw: (NativeTestWire) -> Void) {
      wire.u8(NativeSwiftWireOpcode.impulseStart).float(impulseDuration).float(impulseStart)
      draw(wire)
      wire.u8(NativeSwiftWireOpcode.impulseProcess)
      draw(wire)
      // Closes the process body and the impulse.
      wire.end(2)
    }

    /// A custom component (``customComponentID``, config ``firstConfig``) that also draws a
    /// rectangle inside the impulse window.
    static func customComponentDrawingInTheImpulse() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(firstConfigTextID).utf8(firstConfig)
      wire.beginRoot()
      wire.u8(Op.layoutContent).int(NativeTestWire.rootComponentID + 1)
      wire.u8(Op.layoutCustom).int(customComponentID).int(NativeTestWire.noAnimationID)
        .int(firstConfigTextID).int(0)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      // Closes the custom component, the content and the root.
      wire.end(3)
      return wire.data
    }

    /// A text component (``textComponentID``) showing ``boxLabel``, which also draws ``boxLabel``
    /// as a second text inside the impulse window.
    static func textDrawingASecondTextInTheImpulse() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(labelTextID).utf8(boxLabel)
      wire.beginRoot()
      // TextLayout: component, animation, text, colour, size, style, weight, family, alignment,
      // overflow, maximum lines (as `NativeTestWire.text(id:reading:)` writes it).
      wire.u8(Op.layoutText).int(textComponentID).int(0).int(labelTextID)
        .int(NativeTestDocuments.opaqueBlack)
      wire.float(textSize).int(0).float(normalFontWeight).int(-1).int(1).int(1).int(1)
      impulse(into: wire) { wire in
        // DrawText: text, start, end, context start, context end, x, y, right to left.
        wire.u8(Op.drawText).int(labelTextID).int(0).int(boxLabel.utf16.count).int(0)
          .int(boxLabel.utf16.count).float(0).float(0).u8(0)
      }
      // Closes the text component and the root.
      wire.end(2)
      return wire.data
    }

    @Test func aCustomComponentKeepsItsHostViewWhenItsDrawingAppears() async throws {
      var dismantledConfigs: [String] = []
      let registry = RemoteComposeNativeCustomComponentRegistry()
      registry.register(
        Self.firstConfig, makeUIView: { _ in UIView() },
        dismantleUIView: { _ in dismantledConfigs.append(Self.firstConfig) })
      let shown = try await Self.engineAndView(
        showing: Self.customComponentDrawingInTheImpulse(), frameAt: Self.beforeTheImpulse,
        customComponents: registry)
      let component = try Self.componentView(Self.customComponentID, in: shown.view)
      let hostViewBefore = try #require(
        component.subviews.first { $0 is NativeCustomComponentView })

      let accepted = try await shown.update(toFrameAt: Self.insideTheImpulse)

      #expect(accepted)
      #expect(component.subviews.contains { $0 is NativeCanvasView }, "the drawing is not shown")
      #expect(component.subviews.contains { $0 === hostViewBefore })
      #expect(dismantledConfigs.isEmpty, "the host view was dismantled: \(dismantledConfigs)")
    }

    @Test func aTextComponentShowsALabelPerTextItDrawsThisFrame() async throws {
      let shown = try await Self.engineAndView(
        showing: Self.textDrawingASecondTextInTheImpulse(), frameAt: Self.beforeTheImpulse)
      let component = try Self.componentView(Self.textComponentID, in: shown.view)
      let labelsBefore = component.subviews.filter { $0 is NativeTextLabel }.count

      let accepted = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let labelsInside = component.subviews.filter { $0 is NativeTextLabel }.count

      #expect(accepted, "a frame that adds a drawn text was refused")
      #expect(labelsBefore == 1 && labelsInside == 2, "labels: \(labelsBefore), \(labelsInside)")
      #expect(try Self.componentView(Self.textComponentID, in: shown.view) === component)
    }

    static let imageComponentID = 30
    static let bitmapID = 31
    /// The bitmap's width and height, in pixels.
    static let bitmapSide = 2

    /// A `bitmapSide`-square opaque red PNG.
    static func redPNG() throws -> Data {
      let size = CGSize(width: bitmapSide, height: bitmapSide)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(origin: .zero, size: size))
      }
      return try #require(image.pngData())
    }

    /// An image component (``imageComponentID``) showing ``bitmapID``, which also draws the bitmap
    /// a second time inside the impulse window.
    static func imageDrawingASecondBitmapInTheImpulse() throws -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.inlinePNG(id: bitmapID, try redPNG(), width: bitmapSide, height: bitmapSide)
      wire.beginRoot()
      wire.u8(Op.layoutImage).int(imageComponentID).int(NativeTestWire.noAnimationID)
        .int(bitmapID).int(NativeSwiftImageScaleType.fillBounds).float(1)
      let wholeBitmap: [Float] = [0, 0, Float(bitmapSide), Float(bitmapSide)]
      impulse(into: wire) { wire in
        wire.drawBitmapScaled(
          imageID: bitmapID, source: wholeBitmap, destination: impulseRect,
          scaleType: NativeSwiftImageScaleType.fillBounds, scaleFactor: 1)
      }
      // Closes the image component and the root.
      wire.end(2)
      return wire.data
    }

    @Test func anImageComponentShowsAnImageViewPerBitmapItDrawsThisFrame() async throws {
      let shown = try await Self.engineAndView(
        showing: try Self.imageDrawingASecondBitmapInTheImpulse(), frameAt: Self.beforeTheImpulse)
      let component = try Self.componentView(Self.imageComponentID, in: shown.view)
      let imageViewsBefore = component.subviews.filter { $0 is NativeImageView }.count

      let accepted = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let imageViewsInside = component.subviews.filter { $0 is NativeImageView }.count

      #expect(accepted, "a frame that adds a drawn bitmap was refused")
      #expect(
        imageViewsBefore == 1 && imageViewsInside == 2,
        "image views: \(imageViewsBefore), \(imageViewsInside)")
      #expect(try Self.componentView(Self.imageComponentID, in: shown.view) === component)
    }

    static let outerBoxID = 40
    static let innerBoxID = 41

    /// A box whose content holds an inner box and also draws a rectangle inside the impulse
    /// window, behind the inner box.
    static func boxDrawingBehindItsChildInTheImpulse() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(outerBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      wire.u8(Op.layoutContent).int(outerBoxID + contentIDOffset)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      wire.box(id: innerBoxID, size: boxSide, content: innerBoxID + contentIDOffset)
      // Closes the content, the outer box and the root.
      wire.end(3)
      return wire.data
    }

    @Test func aCanvasAddedToAComponentWithChildrenIsShownBehindThem() async throws {
      let shown = try await Self.engineAndView(
        showing: Self.boxDrawingBehindItsChildInTheImpulse(), frameAt: Self.beforeTheImpulse)
      let inner = try Self.componentView(Self.innerBoxID, in: shown.view)
      let parent = try #require(inner.superview)

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let canvasIndex = parent.subviews.firstIndex { $0 is NativeCanvasView }
      let childIndex = parent.subviews.firstIndex { $0 === inner }

      let canvas = try #require(canvasIndex, "the drawing is not shown")
      #expect(canvas < (childIndex ?? Int.max), "the canvas is drawn over the child")
    }

    // MARK: - Round 2

    static let fitBoxID = 50
    static let tooWideBoxID = 51
    static let fittingBoxID = 52

    /// A FitBox whose first alternative, a tappable box wider than the document, never fits, so
    /// layout hides it and shows the second; beside it the canvas that draws in the impulse window.
    static func fitBoxHidingATappableAlternativeBesideAnImpulseCanvas() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataFloat).int(tappedFloatID).float(0)
      wire.beginRoot()
      wire.beginCanvas(
        id: impulseCanvasID, side: boxSide, contentID: impulseCanvasContentID)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      // Closes the canvas content and the canvas.
      wire.end(2)
      wire.u8(Op.layoutFitBox).int(fitBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      wire.u8(Op.layoutContent).int(fitBoxID + contentIDOffset)
      wire.u8(Op.layoutBox).int(tooWideBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(Float(documentSide * 2))
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxSide)
      wire.u8(Op.modifierClick)
      wire.u8(Op.valueFloatChangeAction).int(tappedFloatID).float(1)
      wire.end()
      wire.u8(Op.layoutContent).int(tooWideBoxID + contentIDOffset)
      // Closes the content and the too-wide box.
      wire.end(2)
      wire.box(id: fittingBoxID, size: boxSide, content: fittingBoxID + contentIDOffset)
      // Closes the FitBox content, the FitBox and the root.
      wire.end(3)
      return wire.data
    }

    @Test func aDrawingOnlyFrameAnnouncesNothingWhileLayoutHidesAnElement() async throws {
      let shown = try await Self.engineAndView(
        showing: Self.fitBoxHidingATappableAlternativeBesideAnImpulseCanvas(),
        frameAt: Self.beforeTheImpulse)
      let hidden = try Self.componentView(Self.tooWideBoxID, in: shown.view)
      try #require(hidden.isHidden, "the FitBox shows the alternative that does not fit")

      let announcedWhenShown = shown.announcements.count

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      _ = try await shown.update(toFrameAt: Self.afterTheImpulse)

      #expect(
        shown.announcements.count == announcedWhenShown,
        "VoiceOver was told a drawing-only frame changed")
    }

    /// A text component (``textComponentID``) showing ``boxLabel`` that also draws a rectangle
    /// inside the impulse window, so its text's command index moves while its label count stays.
    static func textDrawingARectangleInTheImpulse() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(labelTextID).utf8(boxLabel)
      wire.beginRoot()
      // TextLayout: component, animation, text, colour, size, style, weight, family, alignment,
      // overflow, maximum lines (as `NativeTestWire.text(id:reading:)` writes it).
      wire.u8(Op.layoutText).int(textComponentID).int(0).int(labelTextID)
        .int(NativeTestDocuments.opaqueBlack)
      wire.float(textSize).int(0).float(normalFontWeight).int(-1).int(1).int(1).int(1)
      impulse(into: wire) { wire in
        wire.u8(Op.drawRect)
        for edge in impulseRect { wire.float(edge) }
      }
      // Closes the text component and the root.
      wire.end(2)
      return wire.data
    }

    @Test func aLabelsIdentifierFollowsItsCommandIndex() async throws {
      let shown = try await Self.engineAndView(
        showing: Self.textDrawingARectangleInTheImpulse(), frameAt: Self.beforeTheImpulse)
      let component = try Self.componentView(Self.textComponentID, in: shown.view)

      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let labels = component.subviews.compactMap { $0 as? NativeTextLabel }

      // The rectangle is the component's first command, so its text is the second.
      #expect(labels.map(\.accessibilityIdentifier) == ["rc-native-text-\(Self.textComponentID)-1"])
    }
  }

#endif
