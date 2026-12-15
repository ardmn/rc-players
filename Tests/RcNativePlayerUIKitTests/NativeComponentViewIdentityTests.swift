#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Within one document session the component tree keeps its identity, as AndroidX keeps one
  /// `Component` per component for the whole document (Component.java): a frame that only changes
  /// a component's helpers (its drawing, labels, images, semantics) keeps every component view and
  /// the document view, and replaces only those helpers.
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

    private static let impulseOpcode = 164
    private static let impulseProcessOpcode = 165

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
      wire.u8(impulseOpcode).float(impulseDuration).float(impulseStart)
      wire.u8(Op.drawRect).float(0).float(0).float(10).float(10)
      wire.u8(impulseProcessOpcode)
      wire.u8(Op.drawRect).float(1).float(1).float(20).float(20)
      // Closes the impulse process body and the impulse.
      wire.end(2)
      // Closes the canvas content, the layout content and the canvas.
      wire.end(3)
      tappableBox(into: wire)
      // Closes the root.
      wire.end()
      return wire.data
    }

    /// A 50×50 box (``tappableBoxID``) whose tap writes 1 into ``tappedFloatID``.
    private static func tappableBox(into wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      wire.u8(Op.layoutBox).int(tappableBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(50)
      }
      wire.u8(Op.modifierClick)
      wire.u8(Op.valueFloatChangeAction).int(tappedFloatID).float(1)
      wire.end()
      wire.u8(Op.layoutContent).int(tappableBoxID + 100)
      // Closes the content and the box.
      wire.end(2)
    }

    /// Records the gestures a document view reports.
    @MainActor final class GestureLog {
      var reports: [(componentID: Int, kind: NativeSwiftGestureKind)] = []
    }

    /// A document view on its own engine, with the registry its updates must reuse.
    @MainActor struct EngineAndView {
      let engine: NativePlayerEngine
      let view: NativeDocumentView
      let customComponents: RemoteComposeNativeCustomComponentRegistry
      let gestures: GestureLog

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

    /// Opens ``canvasWithAnImpulseAndATappableBox()`` in an engine and shows its frame at
    /// `timeSeconds` in a laid-out document view.
    static func engineAndView(showingFrameAt timeSeconds: TimeInterval) async throws
      -> EngineAndView
    {
      let (engine, opened) = try await NativePlayerEngine.open(
        data: canvasWithAnImpulseAndATappableBox(), maximumDocumentBytes: maximumDocumentBytes)
      let frame =
        if timeSeconds == beforeTheImpulse { opened } else {
          try await engine.frame(at: timeSeconds, wallClock: nil)
        }
      let document = try model(of: frame, at: timeSeconds)
      let customComponents = RemoteComposeNativeCustomComponentRegistry()
      let gestures = GestureLog()
      let view = NativeDocumentView(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents, contentSizing: .fitDocument,
        onGesture: { [gestures] componentID, kind, _ in
          gestures.reports.append((componentID, kind))
        },
        onClickArea: { _, _ in }, onCustomReturn: { _, _, _ in }, onScrollLayout: { _ in true })
      view.frame = CGRect(x: 0, y: 0, width: documentSide, height: documentSide)
      view.layoutIfNeeded()
      return EngineAndView(
        engine: engine, view: view, customComponents: customComponents, gestures: gestures)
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
        componentViewList(in: view).first {
          $0.accessibilityIdentifier == "rc-native-component-\(componentID)"
        }, "no view for component \(componentID)")
    }

    // MARK: - Identity across frames whose drawing differs

    @Test func everyComponentViewSurvivesAFrameWhoseDrawingAppears() async throws {
      let shown = try await Self.engineAndView(showingFrameAt: Self.beforeTheImpulse)
      try #require(Self.canvasCount(in: shown.view) == 0, "the frame before the impulse draws")
      let viewsBefore = try Self.componentViews(in: shown.view)
      let documentViewBefore = ObjectIdentifier(shown.view)

      let accepted = try await shown.update(toFrameAt: Self.insideTheImpulse)

      try #require(
        Self.canvasCount(in: shown.view) > 0, "the frame inside the impulse draws nothing")
      #expect(accepted, "the update of a frame that only adds drawing was refused")
      #expect(ObjectIdentifier(shown.view) == documentViewBefore)
      #expect(try Self.componentViews(in: shown.view) == viewsBefore)
    }

    @Test func everyComponentViewSurvivesAFrameWhoseDrawingDisappears() async throws {
      let shown = try await Self.engineAndView(showingFrameAt: Self.insideTheImpulse)
      try #require(
        Self.canvasCount(in: shown.view) > 0, "the frame inside the impulse draws nothing")
      let viewsBefore = try Self.componentViews(in: shown.view)

      let accepted = try await shown.update(toFrameAt: Self.afterTheImpulse)

      #expect(accepted, "the update of a frame that only removes drawing was refused")
      #expect(try Self.componentViews(in: shown.view) == viewsBefore)
    }

    // MARK: - Helpers follow the frame

    @Test func theCanvasFollowsTheFrameAndStaysBelowChildComponents() async throws {
      let shown = try await Self.engineAndView(showingFrameAt: Self.beforeTheImpulse)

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
      let shown = try await Self.engineAndView(showingFrameAt: Self.beforeTheImpulse)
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
      let shown = try await Self.engineAndView(showingFrameAt: Self.beforeTheImpulse)
      _ = try await shown.update(toFrameAt: Self.insideTheImpulse)
      let box = try Self.componentView(Self.tappableBoxID, in: shown.view)

      let activated = Self.activate(box)

      #expect(activated, "the tappable box offers no accessibility activation")
      #expect(
        shown.gestures.reports.contains { $0.componentID == Self.tappableBoxID && $0.kind == .tap },
        "reported gestures: \(shown.gestures.reports)")
    }

    /// Activates `view` as VoiceOver would: the view itself, or else the first of its accessibility
    /// elements that accepts.
    private static func activate(_ view: UIView) -> Bool {
      if view.accessibilityActivate() { return true }
      let elements = (view.accessibilityElements ?? []).compactMap { $0 as? NSObject }
      return elements.contains { $0.accessibilityActivate() }
    }

    // MARK: - Rejection of another tree

    @Test func anUpdateToADocumentOfAnotherTreeIsRefused() async throws {
      let shown = try await Self.engineAndView(showingFrameAt: Self.beforeTheImpulse)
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

    // MARK: - New bytes with the same tree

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

    /// A root holding the 50×50 box ``tappableBoxID``, described as ``boxLabel`` to VoiceOver when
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
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(50)
      }
      wire.u8(Op.layoutContent).int(tappableBoxID + 100)
      // Closes the content, the box and the root.
      wire.end(3)
      return wire.data
    }

    /// A laid-out document view showing `data`'s first frame, with its registry.
    static func documentView(
      showing data: Data,
      customComponents: RemoteComposeNativeCustomComponentRegistry = .init()
    ) async throws -> NativeDocumentView {
      let document = try await firstFrameModel(of: data)
      let view = NativeDocumentView(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents, onGesture: { _, _, _ in }, onClickArea: { _, _ in },
        onCustomReturn: { _, _, _ in }, onScrollLayout: { _ in true })
      view.frame = CGRect(x: 0, y: 0, width: documentSide, height: documentSide)
      view.layoutIfNeeded()
      return view
    }

    static func firstFrameModel(of data: Data) async throws -> NativeDocument {
      let (_, frame) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: maximumDocumentBytes)
      return try model(of: frame, at: beforeTheImpulse)
    }

    /// Updates `view` to `data`'s first frame and lays it out; returns whether it was accepted.
    static func update(
      _ view: NativeDocumentView, toBytes data: Data,
      customComponents: RemoteComposeNativeCustomComponentRegistry
    ) async throws -> Bool {
      let document = try await firstFrameModel(of: data)
      let accepted = view.update(
        document: document, resources: try resourceStore(of: document),
        customComponents: customComponents, sessionChanged: true)
      view.layoutIfNeeded()
      return accepted
    }

    /// The labels of the accessibility elements the document view lists.
    static func accessibilityLabels(of view: NativeDocumentView) -> [String] {
      (view.accessibilityElements ?? []).compactMap { ($0 as? NSObject)?.accessibilityLabel }
    }

    @Test func aComponentGainingSemanticsKeepsItsViewAndListsItsElement() async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let view = try await Self.documentView(
        showing: Self.box(isDescribed: false), customComponents: registry)
      let viewsBefore = try Self.componentViews(in: view)

      let accepted = try await Self.update(
        view, toBytes: Self.box(isDescribed: true), customComponents: registry)

      #expect(accepted, "a same-tree document that adds semantics was refused")
      #expect(try Self.componentViews(in: view) == viewsBefore)
      #expect(Self.accessibilityLabels(of: view).contains(Self.boxLabel))
    }

    @Test func aComponentLosingSemanticsKeepsItsViewAndDropsItsElement() async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let view = try await Self.documentView(
        showing: Self.box(isDescribed: true), customComponents: registry)
      try #require(Self.accessibilityLabels(of: view).contains(Self.boxLabel))
      let viewsBefore = try Self.componentViews(in: view)

      let accepted = try await Self.update(
        view, toBytes: Self.box(isDescribed: false), customComponents: registry)

      #expect(accepted, "a same-tree document that drops semantics was refused")
      #expect(try Self.componentViews(in: view) == viewsBefore)
      #expect(!Self.accessibilityLabels(of: view).contains(Self.boxLabel))
    }

    /// A root holding the 50×50 box ``tappableBoxID``, with a tap action when `isTappable`.
    static func boxOnly(isTappable: Bool) -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(NativeSwiftWireOpcode.dataFloat).int(tappedFloatID).float(0)
      wire.beginRoot()
      if isTappable {
        tappableBox(into: wire)
      } else {
        wire.box(id: tappableBoxID, size: 50, content: tappableBoxID + 100)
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
  }

#endif
