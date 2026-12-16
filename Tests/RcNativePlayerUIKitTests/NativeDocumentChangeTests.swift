#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// The player shows another document in new views, as AndroidX builds a new component tree for
  /// each document it loads, and keeps its views when it reopens the same bytes.
  @MainActor @Suite struct NativeDocumentChangeTests {
    typealias Identity = NativeComponentViewIdentityTests
    typealias Op = NativeSwiftWireOpcode

    /// The canvas that reads the bitmap, its layout content and its canvas content.
    static let readingCanvasID = 2
    static let readingCanvasLayoutContentID = 3
    static let readingCanvasContentID = 4
    /// The colour the first document draws into the bitmap: opaque green, unlike the red bitmap.
    static let greenARGB = 0xff00_ff00
    /// `DrawToBitmap`'s mode that erases the target to the operation's colour.
    static let erasesTarget = 0
    /// `DrawToBitmap`'s target id that sends later draws back to the node's own canvas.
    static let backToCanvas = 0
    /// A frame time after the first frame, so rendering it installs another frame.
    static let aLaterFrame: TimeInterval = 1
    /// Opaque red, as an RGBA pixel.
    static let redPixel: [UInt8] = [255, 0, 0, 255]

    /// `RcGraphicsLayerModifier`'s ROTATION_Z attribute id (the low 10 bits of a tag).
    static let rotationZAttributeID = 4
    /// A tag's data type for a float, in bits 10-11.
    static let floatDataType = 1
    static let dataTypeShift = 10
    static let rotationZFloatTag = rotationZAttributeID | floatDataType << dataTypeShift
    static let rotationDegrees: Float = 30

    // MARK: - Documents

    /// A ``Identity/boxSide`` canvas drawing the red ``Identity/bitmapID`` over its whole area; when
    /// `writesGreen`, the root first draws opaque green into that bitmap.
    static func canvasReadingTheBitmap(writesGreen: Bool) throws -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.inlinePNG(
        id: Identity.bitmapID, try Identity.redPNG(), width: Identity.bitmapSide,
        height: Identity.bitmapSide)
      wire.beginRoot()
      if writesGreen {
        wire.u8(Op.drawToBitmap).int(Identity.bitmapID).int(erasesTarget).int(greenARGB)
        wire.u8(Op.drawToBitmap).int(backToCanvas).int(erasesTarget).int(0)
      }
      wire.u8(Op.layoutCanvas).int(readingCanvasID).int(NativeTestWire.noAnimationID)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Identity.boxSide)
      }
      wire.u8(Op.layoutContent).int(readingCanvasLayoutContentID)
      wire.u8(Op.layoutCanvasContent).int(readingCanvasContentID)
      wire.drawBitmapScaled(
        imageID: Identity.bitmapID,
        source: [0, 0, Float(Identity.bitmapSide), Float(Identity.bitmapSide)],
        destination: [0, 0, Identity.boxSide, Identity.boxSide],
        scaleType: NativeSwiftImageScaleType.fillBounds, scaleFactor: 1)
      // Closes the canvas content, the layout content, the canvas and the root.
      wire.end(4)
      return wire.data
    }

    /// The box ``Identity/tappableBoxID``, turned by a ``rotationDegrees`` graphics layer when
    /// `rotation` is `.turned`, by a zero-degree one when `.zero`, and without one when nil.
    static func box(rotation: Rotation?) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(Identity.tappableBoxID).int(NativeTestWire.noAnimationID).int(1)
        .int(1)
      if let rotation {
        wire.u8(Op.modifierGraphicsLayer).int(1)
        wire.int(rotationZFloatTag).float(rotation == .turned ? rotationDegrees : 0)
      }
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Identity.boxSide)
      }
      wire.u8(Op.layoutContent).int(Identity.tappableBoxID + Identity.contentIDOffset)
      // Closes the content, the box and the root.
      wire.end(3)
      return wire.data
    }

    enum Rotation { case turned, zero }

    /// The custom component's text return channel, and the text it writes.
    static let draftReturn = RemoteComposeNativeTextReturnProperty(1)
    static let draftTextID = 41
    static let draft = "draft"
    /// Enough boxes that their document opens well after a one-component one.
    static let boxesOpeningSlowly = 2_000

    /// A root holding the custom component ``Identity/customComponentID`` with
    /// ``Identity/firstConfig`` and the text return channel ``draftReturn``; `declaresAFloat` adds
    /// an unused float, so the bytes differ while the tree is the same.
    static func customComponent(declaresAFloat: Bool) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.u8(Op.dataText).int(Identity.firstConfigTextID).utf8(Identity.firstConfig)
      wire.u8(Op.dataText).int(draftTextID).utf8("")
      if declaresAFloat { wire.u8(Op.dataFloat).int(Identity.tappedFloatID).float(0) }
      wire.beginRoot()
      wire.u8(Op.layoutContent).int(NativeTestWire.rootComponentID + 1)
      wire.u8(Op.layoutCustom).int(Identity.customComponentID).int(NativeTestWire.noAnimationID)
        .int(Identity.firstConfigTextID).int(1)
        .u16(draftReturn.id).u16(NativeSwiftCustomPropertyType.textReturn).int(draftTextID)
      // Closes the custom component, the content and the root.
      wire.end(3)
      return wire.data
    }

    // MARK: - Helpers

    /// Records which host views a registry made and dismantled for ``Identity/firstConfig``.
    /// A host text field that runs ``onLeavingWindow`` when it leaves its window.
    final class LeavingWindowField: UITextField {
      var onLeavingWindow: (() -> Void)?

      override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil { onLeavingWindow?() }
        super.willMove(toWindow: newWindow)
      }
    }

    @MainActor final class HostViewLog {
      var made: [LeavingWindowField] = []
      /// The component each made view was made for, in the same order.
      var components: [RemoteComposeNativeCustomComponent] = []
      var dismantled: [UIView] = []
      /// Run once, by the next update of a host view, then cleared.
      var onNextUpdate: (() -> Void)?

      /// A registry whose ``Identity/firstConfig`` host view is a text field logged here.
      func registry() -> RemoteComposeNativeCustomComponentRegistry {
        let registry = RemoteComposeNativeCustomComponentRegistry()
        registry.register(
          Identity.firstConfig,
          makeUIView: { [self] component in
            let field = LeavingWindowField()
            made.append(field)
            components.append(component)
            return field
          },
          updateUIView: { [self] _, _ in
            let action = onNextUpdate
            onNextUpdate = nil
            action?()
          },
          dismantleUIView: { [self] view in dismantled.append(view) })
        return registry
      }
    }

    /// A player in a key window showing `data`, opened and settled.
    static func player(
      showing data: Data, customComponents: RemoteComposeNativeCustomComponentRegistry? = nil,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in }
    ) async throws -> (player: RemoteComposeNativePlayerView, window: UIWindow) {
      let frame = CGRect(x: 0, y: 0, width: Identity.documentSide, height: Identity.documentSide)
      let window = UIWindow(frame: frame)
      let player = RemoteComposeNativePlayerView(
        data: data, executionLimits: executionLimits, customComponents: customComponents,
        resourceResolver: nil, onEvent: onEvent, onError: { _ in })
      player.frame = frame
      window.addSubview(player)
      window.makeKeyAndVisible()
      try await settle(player)
      return (player, window)
    }

    /// Whether `player` shows an error message.
    static func showsAnError(_ player: RemoteComposeNativePlayerView) -> Bool {
      player.subviews.contains { ($0 as? UILabel)?.isHidden == false }
    }

    /// Lays `player` out until it has opened its document and has no work left.
    static func settle(_ player: RemoteComposeNativePlayerView) async throws {
      try await waitUntil("the player settles", within: 60) {
        for subview in player.subviews { subview.setNeedsLayout() }
        player.layoutIfNeeded()
        return !player.isOpeningDocument && !player.isBusy
      }
    }

    /// The document view `player` shows.
    static func documentView(of player: RemoteComposeNativePlayerView) throws
      -> NativeDocumentView
    {
      try #require(player.subviews.lazy.compactMap { $0 as? NativeDocumentView }.first)
    }

    /// The canvas drawn inside the reading canvas component.
    static func readingCanvas(in view: UIView) throws -> NativeCanvasView {
      let component = try Identity.componentView(readingCanvasID, in: view)
      return try #require(
        Identity.componentViewList(in: component).lazy.flatMap(\.subviews)
          .compactMap { $0 as? NativeCanvasView }.first)
    }

    /// Draws every canvas in `view` back to front, as a display pass does, so the root's
    /// `DrawToBitmap` runs before the reading canvas reads the bitmap.
    static func drawCanvases(in view: UIView) {
      for component in Identity.componentViewList(in: view) {
        for case let canvas as NativeCanvasView in component.subviews {
          canvas.layer.displayIfNeeded()
        }
      }
    }

    /// The top-left pixel `canvas` draws now, as RGBA.
    static func firstPixel(of canvas: NativeCanvasView) throws -> [UInt8] {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let rendered = UIGraphicsImageRenderer(bounds: canvas.bounds, format: format).image { _ in
        canvas.draw(canvas.bounds)
      }
      let image = try #require(rendered.cgImage)
      var pixel = [UInt8](repeating: 0, count: 4)
      let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
        guard
          let context = CGContext(
            data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return true
      }
      try #require(drawn)
      return pixel
    }

    // MARK: - Another document

    @Test func anotherDocumentReadsItsOwnBitmapNotOneThePreviousDocumentDrewInto() async throws {
      let shown = try await Self.player(showing: Self.canvasReadingTheBitmap(writesGreen: true))
      Self.drawCanvases(in: shown.player)
      let documentViewBefore = try Self.documentView(of: shown.player)

      shown.player.load(try Self.canvasReadingTheBitmap(writesGreen: false))
      try await Self.settle(shown.player)
      Self.drawCanvases(in: shown.player)

      #expect(try Self.documentView(of: shown.player) !== documentViewBefore)
      #expect(try Self.firstPixel(of: Self.readingCanvas(in: shown.player)) == Self.redPixel)
    }

    @Test func anotherDocumentOfTheSameTreeGetsNewViews() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let documentViewBefore = try Self.documentView(of: shown.player)

      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await Self.settle(shown.player)

      #expect(try Self.documentView(of: shown.player) !== documentViewBefore)
      #expect(log.made.count == 2)
    }

    @Test func anotherDocumentReopenedBeforeItsFirstFrameStillGetsNewViews() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let documentViewBefore = try Self.documentView(of: shown.player)

      shown.player.load(Self.customComponent(declaresAFloat: true))
      // Another Android compatibility reopens the new bytes before their first frame is shown.
      shown.player.androidCompatibility = .enabled
      try await Self.settle(shown.player)

      #expect(try Self.documentView(of: shown.player) !== documentViewBefore)
      #expect(log.made.count == 2)
    }

    @Test func anotherDocumentThatFailedToOpenGetsNewViewsWhenItOpensOnRetry() async throws {
      let log = HostViewLog()
      let firstDocument = Self.customComponent(declaresAFloat: false)
      let secondDocument = Self.customComponent(declaresAFloat: true)
      let shown = try await Self.player(
        showing: firstDocument, customComponents: log.registry(),
        executionLimits: try RemoteComposeNativeExecutionLimits(
          maximumDocumentBytes: firstDocument.count))
      let documentViewBefore = try Self.documentView(of: shown.player)
      shown.player.load(secondDocument)
      try await Self.settle(shown.player)
      try #require(log.made.count == 1, "the second document opened despite its size limit")

      shown.player.configureExecutionLimits(
        try RemoteComposeNativeExecutionLimits(maximumDocumentBytes: secondDocument.count))
      try await Self.settle(shown.player)

      #expect(try Self.documentView(of: shown.player) !== documentViewBefore)
      #expect(log.made.count == 2)
    }

    @Test func anotherDocumentLoadedWhileAFrameInstallsGetsNewViews() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let documentViewBefore = try Self.documentView(of: shown.player)
      let secondDocument = Self.customComponent(declaresAFloat: true)
      log.onNextUpdate = { [weak player = shown.player] in player?.load(secondDocument) }

      // The host view's update, raised while this frame installs, loads the second document.
      shown.player.renderFrame(at: Self.aLaterFrame)
      try await Self.settle(shown.player)

      try #require(log.onNextUpdate == nil, "no frame updated the host view")
      #expect(try Self.documentView(of: shown.player) !== documentViewBefore)
      #expect(log.made.count == 2)
    }

    @Test func aDocumentLoadedByTheReplyToAnAbandonedSendIsTheOneInstalled() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let component = try #require(log.components.first)
      // Slower to open than the second document, so a second document that still opened would be
      // installed first and seen here.
      let lastDocument = NativeTestDocuments.manyIntegers(count: Self.boxesOpeningSlowly)
      component.send(Self.draft, to: Self.draftReturn) { [weak player = shown.player] accepted in
        if !accepted { player?.load(lastDocument) }
      }

      // Loading drops the queued send, and its reply loads a third document.
      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await Self.settle(shown.player)

      #expect(log.made.count == 1, "the superseded second document was installed")
      #expect(log.dismantled.count == 1)
    }

    @Test func aFrameAskedForByTheReplyToAnAbandonedSendIsNotDrawnByTheReplacedSession()
      async throws
    {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let component = try #require(log.components.first)
      component.send(Self.draft, to: Self.draftReturn) { [weak player = shown.player] _ in
        player?.renderFrame(at: Self.aLaterFrame)
      }

      shown.player.load(Self.box(rotation: nil))
      try await Self.settle(shown.player)

      #expect(log.made.count == 1, "the replaced session drew a frame")
    }

    @Test func inputQueuedByTheReplyToAnAbandonedSendIsNotTakenByTheReplacedSession()
      async throws
    {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let component = try #require(log.components.first)
      var queuedByTheReply: [Bool] = []
      component.send(Self.draft, to: Self.draftReturn) { [weak player = shown.player] _ in
        guard let player else { return }
        queuedByTheReply.append(player.enqueueForTesting(.clickAreas(x: 0, y: 0)))
      }

      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await Self.settle(shown.player)

      #expect(queuedByTheReply == [false])
    }

    @Test func aReplyThatMovesThePlayerToTheBackgroundKeepsTheLoadForActivation() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let component = try #require(log.components.first)
      var replied = false
      component.send(Self.draft, to: Self.draftReturn) { [weak player = shown.player] _ in
        replied = true
        // SwiftPM runs without a window scene, so the scene notification is delivered directly.
        player?.perform(NSSelectorFromString("sceneDidEnterBackground"))
      }

      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await waitUntil("the dropped send is answered") { replied }
      shown.player.perform(NSSelectorFromString("sceneDidActivate"))
      try await Self.settle(shown.player)

      #expect(log.made.count == 2, "the second document did not open on activation")
    }

    @Test func aRefusedSendOfTheReplacedTreeThatLoadsAnOversizedDocumentShowsItsError()
      async throws
    {
      let log = HostViewLog()
      let secondDocument = Self.customComponent(declaresAFloat: true)
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry(),
        executionLimits: try RemoteComposeNativeExecutionLimits(
          maximumDocumentBytes: secondDocument.count))
      let field = try #require(log.made.first)
      let component = try #require(log.components.first)
      let oversized = NativeTestDocuments.manyIntegers(count: Self.boxesOpeningSlowly)
      var replied = false
      // The first document's tree leaves the window while the second one installs.
      field.onLeavingWindow = { [weak player = shown.player] in
        component.send(Self.draft, to: Self.draftReturn) { _ in
          replied = true
          player?.load(oversized)
        }
      }

      shown.player.load(secondDocument)
      try await waitUntil("the refused send is answered") { replied }
      try await Self.settle(shown.player)

      #expect(Self.showsAnError(shown.player))
    }

    @Test func aHostViewUpdateThatLoadsAnOversizedDocumentWhileInstallingShowsItsError()
      async throws
    {
      let log = HostViewLog()
      let secondDocument = Self.customComponent(declaresAFloat: true)
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry(),
        executionLimits: try RemoteComposeNativeExecutionLimits(
          maximumDocumentBytes: secondDocument.count))
      let oversized = NativeTestDocuments.manyIntegers(count: Self.boxesOpeningSlowly)
      // Runs while the second document's tree is made.
      log.onNextUpdate = { [weak player = shown.player] in player?.load(oversized) }

      shown.player.load(secondDocument)
      try await Self.settle(shown.player)

      #expect(Self.showsAnError(shown.player))
    }

    @Test func aFirstFrameSupersededByAHostViewLoadSendsNoEffects() async throws {
      let log = HostViewLog()
      var events: [RemoteComposeNativePlayerEvent] = []
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry(),
        onEvent: { events.append($0) })
      // Runs while the second document's tree is made.
      log.onNextUpdate = { [weak player = shown.player] in player?.load(Self.box(rotation: nil)) }

      shown.player.load(Self.withAFrameHaptic(Self.customComponent(declaresAFloat: true)))
      try await Self.settle(shown.player)

      #expect(events.isEmpty)
    }

    /// `document` with a haptic in its first frame, outside any action container.
    static func withAFrameHaptic(_ document: Data) -> Data {
      var withHaptic = document
      // The root's closing CONTAINER_END goes back after it.
      let rootEnd = withHaptic.removeLast()
      withHaptic.append(NativeTestWire().u8(Op.hapticFeedback).int(1).data)
      withHaptic.append(rootEnd)
      return withHaptic
    }

    @Test func aCustomComponentOfTheReplacedTreeCannotWriteIntoTheNextDocument() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await Self.settle(shown.player)
      try #require(log.components.count == 2)
      var accepted: [Bool] = []

      log.components[0].send(Self.draft, to: Self.draftReturn) { accepted.append($0) }
      log.components[1].send(Self.draft, to: Self.draftReturn) { accepted.append($0) }
      try await Self.settle(shown.player)

      #expect(accepted == [false, true])
    }

    // MARK: - The same document reopened

    @Test func aReopenOfALoadedDocumentKeepsItsViewsAndItsCustomComponentWriting() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      shown.player.load(Self.customComponent(declaresAFloat: true))
      try await Self.settle(shown.player)
      let documentViewBefore = try Self.documentView(of: shown.player)
      var accepted: [Bool] = []

      shown.player.androidCompatibility = .enabled
      try await Self.settle(shown.player)
      try #require(log.components.count == 2)
      log.components[1].send(Self.draft, to: Self.draftReturn) { accepted.append($0) }
      try await Self.settle(shown.player)

      #expect(try Self.documentView(of: shown.player) === documentViewBefore)
      #expect(accepted == [true])
    }

    @Test func aReopenOfTheSameDocumentKeepsItsViewsAndTheEditInProgress() async throws {
      let log = HostViewLog()
      let shown = try await Self.player(
        showing: Self.customComponent(declaresAFloat: false), customComponents: log.registry())
      let documentViewBefore = try Self.documentView(of: shown.player)
      let field = try #require(log.made.first)
      try #require(field.becomeFirstResponder(), "the host text field cannot take focus")

      // Another Android compatibility reopens the same bytes in a new session.
      shown.player.androidCompatibility = .enabled
      try await Self.settle(shown.player)

      #expect(try Self.documentView(of: shown.player) === documentViewBefore)
      #expect(log.made.count == 1)
      #expect(log.dismantled.isEmpty)
      #expect(field.isFirstResponder)
    }

    // MARK: - Graphics layers

    @Test(arguments: [nil, Rotation.zero])
    func aBoxWhoseGraphicsLayerTurnsNothingIsNotTurned(next: Rotation?) async throws {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let view = try await Identity.documentView(
        showing: Self.box(rotation: .turned), customComponents: registry)
      let box = try Identity.componentView(Identity.tappableBoxID, in: view)
      try #require(!CATransform3DIsIdentity(box.layer.transform), "the box was never turned")

      let accepted = try await Identity.update(
        view, toBytes: Self.box(rotation: next), customComponents: registry)

      #expect(accepted)
      #expect(try Identity.componentView(Identity.tappableBoxID, in: view) === box)
      #expect(CATransform3DIsIdentity(box.layer.transform))
    }
  }
#endif
