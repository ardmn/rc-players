#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A frame that changes only what a component shows keeps every component view, as AndroidX
  /// builds its `Component`s once per document (CoreDocument.java:1296-1357 at 2aaa8d5aa2cf).
  @MainActor @Suite struct NativeAppKitComponentViewIdentityTests {
    static let documentSide = 200
    static let boxSide: Float = 50
    /// The side of a box nested inside another box.
    static let innerBoxSide: Float = 20
    /// A component's content component id: the component's id plus this.
    static let contentIDOffset = 100

    /// The canvas that draws a rectangle only inside the impulse window.
    static let impulseCanvasID = 2
    static let impulseCanvasContentID = 4
    /// The tappable box beside the canvas; its tap runs host action ``tapActionID``.
    static let tappableBoxID = 10
    static let tapActionID = 7
    /// The text component beside the canvas, showing ``label``.
    static let textComponentID = 20
    static let labelTextID = 50
    static let label = "Play"
    /// The text component's font size and weight, as the wire's TextLayout writes them.
    static let textSize: Float = 16
    static let textWeight: Float = 400
    /// The TextLayout family id that selects the default font.
    static let defaultFontFamily = -1
    static let oneLine = 1

    /// The impulse's window, in seconds of document time: it opens at `impulseStart` and lasts
    /// `impulseDuration`.
    static let impulseStart: Float = 0.5
    static let impulseDuration: Float = 1
    /// A second window, disjoint from the first, for documents that draw differently in each.
    static let secondImpulseStart: Float = 2
    /// A time inside the first window.
    static let insideTheImpulse: TimeInterval = 0.6
    /// A time after the first window closes and before the second opens.
    static let afterTheImpulse: TimeInterval = 1.8
    /// A time inside the second window.
    static let insideTheSecondImpulse: TimeInterval = 2.5
    /// The rectangle drawn inside the impulse window, `[left, top, right, bottom]`.
    static let impulseRect: [Float] = [0, 0, 10, 10]
    /// A rectangle of another aspect than the bitmap, so cropping it is visible.
    static let wideRect: [Float] = [0, 0, 40, 10]

    /// `ACCESSIBILITY_SEMANTICS` role byte for no role, as AndroidX's catalog writes it.
    static let noSemanticRole = 255
    static let componentIdentifierPrefix = "rc-native-component-"

    // MARK: - Documents

    /// What an `ACCESSIBILITY_SEMANTICS` operation says about its component.
    struct Semantics {
      var labelTextID = NativeTestWire.noContentDescriptionID
      var role = NativeSwiftAccessibilityRole.button
      var mode = NativeSwiftAccessibilityMode.set
    }

    /// A `side` box `id` with the given modifiers, whose content component `contents` writes into.
    /// Pass `contents` by label: a trailing closure would bind to `onClick`.
    private static func box(
      into wire: NativeTestWire, id: Int, side: Float, semantics: Semantics? = nil,
      visibilityID: Int? = nil, onClick: ((NativeTestWire) -> Void)? = nil,
      contents: (NativeTestWire) -> Void = { _ in }
    ) {
      typealias Op = NativeSwiftWireOpcode
      wire.u8(Op.layoutBox).int(id).int(NativeTestWire.noAnimationID).int(1).int(1)
      if let semantics {
        // Content description, role, no text, no state description, mode, enabled, clickable.
        wire.u8(Op.accessibilitySemantics).int(semantics.labelTextID).u8(semantics.role)
          .int(NativeTestWire.noContentDescriptionID).int(NativeTestWire.noContentDescriptionID)
          .u8(semantics.mode).u8(1).u8(onClick == nil ? 0 : 1)
      }
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(side)
      }
      if let visibilityID { wire.u8(Op.modifierVisibility).int(visibilityID) }
      if let onClick {
        wire.u8(Op.modifierClick)
        onClick(wire)
        wire.end()
      }
      wire.u8(Op.layoutContent).int(id + contentIDOffset)
      contents(wire)
      // Closes the content and the box.
      wire.end(2)
    }

    /// Draws with `draw` only inside the window opening at `start`: its setup on the window's
    /// first frame, its process body on every later frame inside it.
    private static func impulse(
      into wire: NativeTestWire, startingAt start: Float = impulseStart,
      drawing draw: (NativeTestWire) -> Void
    ) {
      wire.u8(NativeSwiftWireOpcode.impulseStart).float(impulseDuration).float(start)
      draw(wire)
      wire.u8(NativeSwiftWireOpcode.impulseProcess)
      draw(wire)
      // Closes the process body and the impulse.
      wire.end(2)
    }

    private static func drawImpulseRect(into wire: NativeTestWire) {
      wire.u8(NativeSwiftWireOpcode.drawRect)
      for edge in impulseRect { wire.float(edge) }
    }

    /// A root holding a canvas that draws only inside the impulse window, a tappable box described
    /// as a button, and a text: frames before, inside and after the window differ only in drawing.
    static func canvasBesideATappableBoxAndAText() -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(NativeSwiftWireOpcode.dataText).int(labelTextID).utf8(label)
      wire.beginRoot()
      wire.beginCanvas(id: impulseCanvasID, side: boxSide, contentID: impulseCanvasContentID)
      impulse(into: wire, drawing: drawImpulseRect)
      // Closes the canvas content and the canvas.
      wire.end(2)
      box(
        into: wire, id: tappableBoxID, side: boxSide,
        semantics: Semantics(labelTextID: labelTextID),
        onClick: { $0.u8(NativeSwiftWireOpcode.hostAction).int(tapActionID) })
      wire.text(id: textComponentID, reading: labelTextID)
      wire.end()
      return wire.data
    }

    static let outerBoxID = 40
    static let innerBoxID = 41

    /// A box whose content holds an inner box and draws a rectangle inside the impulse window.
    static func boxDrawingBesideItsChildInTheImpulse() -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.beginRoot()
      box(
        into: wire, id: outerBoxID, side: boxSide,
        contents: { wire in
          impulse(into: wire, drawing: drawImpulseRect)
          box(into: wire, id: innerBoxID, side: innerBoxSide)
        })
      wire.end()
      return wire.data
    }

    static let imageComponentID = 30
    static let bitmapID = 31
    /// The bitmap's width and height, in pixels.
    static let bitmapSide = 2

    /// A `bitmapSide`-square opaque red PNG.
    static func redPNG() throws -> Data {
      let context = try #require(
        CGContext(
          data: nil, width: bitmapSide, height: bitmapSide, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: bitmapSide, height: bitmapSide))
      let bitmap = try #require(context.makeImage())
      return try #require(
        NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]))
    }

    /// An image component (``imageComponentID``) showing ``bitmapID`` with `scaleType`, whose
    /// content `draws` more inside impulse windows.
    static func imageComponent(scaleType: Int, draws: (NativeTestWire) -> Void) throws -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.inlinePNG(id: bitmapID, try redPNG(), width: bitmapSide, height: bitmapSide)
      wire.beginRoot()
      wire.u8(Op.layoutImage).int(imageComponentID).int(NativeTestWire.noAnimationID)
        .int(bitmapID).int(scaleType).float(1)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(boxSide)
      }
      draws(wire)
      // Closes the image component and the root.
      wire.end(2)
      return wire.data
    }

    /// Draws the whole bitmap into `destination` with `scaleType`.
    private static func drawBitmap(
      into wire: NativeTestWire, destination: [Float], scaleType: Int
    ) {
      let wholeBitmap: [Float] = [0, 0, Float(bitmapSide), Float(bitmapSide)]
      wire.drawBitmapScaled(
        imageID: bitmapID, source: wholeBitmap, destination: destination, scaleType: scaleType,
        scaleFactor: 1)
    }

    /// The image component drawing its bitmap a second time inside the impulse window.
    static func imageDrawingASecondBitmapInTheImpulse() throws -> Data {
      try imageComponent(scaleType: NativeSwiftImageScaleType.fit) { wire in
        impulse(into: wire) { wire in
          drawBitmap(into: wire, destination: impulseRect, scaleType: NativeSwiftImageScaleType.fit)
        }
      }
    }

    /// The image component drawing a second bitmap in both windows: cropped in the first, fitted
    /// in the second, so both frames draw two bitmaps.
    static func imageDrawingACroppedThenAFittedBitmap() throws -> Data {
      try imageComponent(scaleType: NativeSwiftImageScaleType.fit) { wire in
        impulse(into: wire) { wire in
          drawBitmap(into: wire, destination: wideRect, scaleType: NativeSwiftImageScaleType.crop)
        }
        impulse(into: wire, startingAt: secondImpulseStart) { wire in
          drawBitmap(into: wire, destination: wideRect, scaleType: NativeSwiftImageScaleType.fit)
        }
      }
    }

    static let mergingBoxID = 60
    static let buttonChildID = 61
    static let switchBoxID = 62
    /// The integer that shows or hides ``buttonChildID``.
    static let childVisibilityID = 70

    /// A merging box without a role holding a button child that is gone until a tap on the switch
    /// box beside it makes it visible.
    static func mergingBoxWithAHiddenButtonChild() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(Op.dataText).int(labelTextID).utf8(label)
      wire.u8(Op.dataInt).int(childVisibilityID).int(NativeSwiftVisibility.gone)
      wire.beginRoot()
      let merging = Semantics(
        labelTextID: labelTextID, role: noSemanticRole, mode: NativeSwiftAccessibilityMode.merge)
      box(
        into: wire, id: mergingBoxID, side: boxSide, semantics: merging,
        contents: { wire in
          box(
            into: wire, id: buttonChildID, side: innerBoxSide, semantics: Semantics(),
            visibilityID: childVisibilityID)
        })
      box(
        into: wire, id: switchBoxID, side: boxSide, semantics: Semantics(labelTextID: labelTextID),
        onClick: {
          $0.u8(Op.valueIntegerChangeAction).int(childVisibilityID)
            .int(NativeSwiftVisibility.visible)
        })
      wire.end()
      return wire.data
    }

    // MARK: - Inspecting the native tree

    /// Records the events a document view reports to its host.
    @MainActor final class EventLog {
      var actionIDs: [Int] = []
    }

    /// A laid-out document view showing `data`'s first frame, reporting events into `events`.
    static func documentView(showing data: Data, events: EventLog = EventLog()) throws
      -> NativeMacDocumentView
    {
      let view = try NativeAppKitWindowController.makeView(
        data: data,
        onEvent: { [events] event in
          if case .action(let actionID) = event { events.actionIDs.append(actionID) }
        })
      let documentView = try #require(view as? NativeMacDocumentView)
      documentView.frame.size = CGSize(width: documentSide, height: documentSide)
      documentView.layoutSubtreeIfNeeded()
      return documentView
    }

    /// Advances `view` to document time `timeSeconds` and lays it out.
    static func show(_ view: NativeMacDocumentView, at timeSeconds: TimeInterval) throws {
      try view.refresh(timeSeconds: timeSeconds, wallClock: .capture)
      view.layoutSubtreeIfNeeded()
    }

    /// Every view under `view`, depth first.
    static func descendants(of view: NSView) -> [NSView] {
      view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    static func isComponentView(_ view: NSView) -> Bool {
      view.accessibilityIdentifier().hasPrefix(componentIdentifierPrefix)
    }

    /// Every component view under `view`, keyed by its accessibility identifier.
    static func componentViews(in view: NSView) throws -> [String: ObjectIdentifier] {
      let views = descendants(of: view).filter(isComponentView)
      let identifiers = views.map { $0.accessibilityIdentifier() }
      try #require(Set(identifiers).count == views.count, "duplicate identifiers: \(identifiers)")
      return Dictionary(
        uniqueKeysWithValues: views.map { ($0.accessibilityIdentifier(), ObjectIdentifier($0)) })
    }

    static func componentView(_ componentID: Int, in view: NSView) throws -> NSView {
      try #require(
        descendants(of: view).first {
          $0.accessibilityIdentifier() == "\(componentIdentifierPrefix)\(componentID)"
        }, "no view for component \(componentID)")
    }

    static func canvasCount(in view: NSView) -> Int {
      descendants(of: view).filter { $0 is NativeMacCanvasView }.count
    }

    static func imageViews(in component: NSView) -> [NSImageView] {
      component.subviews.compactMap { $0 as? NSImageView }
    }

    /// The listed accessibility element whose identifier ends in `componentID`.
    static func element(of componentID: Int, in view: NativeMacDocumentView)
      -> NSAccessibilityElement?
    {
      (view.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        .first { $0.accessibilityIdentifier()?.hasSuffix("-\(componentID)") == true }
    }

    static func listedIdentifiers(in view: NativeMacDocumentView) -> [String] {
      (view.accessibilityChildren() ?? []).compactMap {
        ($0 as? NSAccessibilityElement)?.accessibilityIdentifier()
      }
    }

    // MARK: - 1, 2: the canvas appears and disappears

    @Test func everyComponentViewSurvivesAFrameWhoseCanvasAppears() throws {
      let view = try Self.documentView(showing: Self.canvasBesideATappableBoxAndAText())
      try #require(Self.canvasCount(in: view) == 0, "the frame before the impulse draws")
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.insideTheImpulse)

      try #require(Self.canvasCount(in: view) > 0, "the frame inside the impulse draws nothing")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    @Test func everyComponentViewSurvivesAFrameWhoseCanvasDisappears() throws {
      let view = try Self.documentView(showing: Self.canvasBesideATappableBoxAndAText())
      try Self.show(view, at: Self.insideTheImpulse)
      try #require(Self.canvasCount(in: view) > 0, "the frame inside the impulse draws nothing")
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.afterTheImpulse)

      #expect(Self.canvasCount(in: view) == 0, "the frame after the impulse still draws")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    // MARK: - 3: a canvas added to a component with children

    @Test func aCanvasAddedToAComponentWithChildrenIsBehindThem() throws {
      let view = try Self.documentView(showing: Self.boxDrawingBesideItsChildInTheImpulse())
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.insideTheImpulse)
      let outer = try Self.componentView(Self.outerBoxID, in: view)
      let canvas = try #require(
        Self.descendants(of: outer).first { $0 is NativeMacCanvasView }, "the drawing is not shown")
      let siblings = try #require(canvas.superview).subviews
      let canvasIndex = try #require(siblings.firstIndex { $0 === canvas })
      let frontIndices = siblings.indices.filter { index in
        Self.isComponentView(siblings[index]) || siblings[index] is NSTextField
          || siblings[index] is NSImageView
      }

      try #require(!frontIndices.isEmpty, "the canvas shares its view with no child component")
      #expect(frontIndices.allSatisfy { canvasIndex < $0 }, "the canvas is over a child")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    // MARK: - 4, 5: an image component's bitmaps change

    @Test func anImageComponentKeepsItsViewWhenItDrawsAnotherBitmap() throws {
      let view = try Self.documentView(showing: try Self.imageDrawingASecondBitmapInTheImpulse())
      let component = try Self.componentView(Self.imageComponentID, in: view)
      let viewsBefore = try Self.componentViews(in: view)
      let imageViewsBefore = Self.imageViews(in: component).count

      try Self.show(view, at: Self.insideTheImpulse)
      let imageViewsInside = Self.imageViews(
        in: try Self.componentView(Self.imageComponentID, in: view)
      ).count

      try #require(imageViewsBefore == 1, "image views before the impulse: \(imageViewsBefore)")
      #expect(imageViewsInside == 2, "image views inside the impulse: \(imageViewsInside)")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    @Test func anImageComponentKeepsItsViewWhenItsBitmapsCropModeChanges() throws {
      let view = try Self.documentView(showing: try Self.imageDrawingACroppedThenAFittedBitmap())
      try Self.show(view, at: Self.insideTheImpulse)
      let croppedFrame = Self.imageViews(
        in: try Self.componentView(Self.imageComponentID, in: view))
      try #require(croppedFrame.count == 2, "image views in the first window: \(croppedFrame)")
      try #require(
        croppedFrame.filter { $0 is NativeMacCroppedImageView }.count == 1,
        "the first window's cropped bitmap is not shown cropped")
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.insideTheSecondImpulse)
      let fittedFrame = Self.imageViews(in: try Self.componentView(Self.imageComponentID, in: view))

      #expect(fittedFrame.count == 2, "image views in the second window: \(fittedFrame)")
      #expect(
        !fittedFrame.contains { $0 is NativeMacCroppedImageView }, "a fitted bitmap is cropped")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    // MARK: - 6: the role a merging node takes changes

    @Test func aMergingNodeKeepsItsViewWhenItsRoleChanges() throws {
      let view = try Self.documentView(showing: Self.mergingBoxWithAHiddenButtonChild())
      try #require(
        try Self.componentView(Self.buttonChildID, in: view).isHidden,
        "the button child is shown before the tap")
      let merging = try #require(Self.element(of: Self.mergingBoxID, in: view))
      try #require(
        merging.accessibilityIdentifier() == "rc-native-generic-\(Self.mergingBoxID)",
        "listed: \(Self.listedIdentifiers(in: view))")
      let viewsBefore = try Self.componentViews(in: view)
      let switchElement = try #require(Self.element(of: Self.switchBoxID, in: view))

      try #require(switchElement.accessibilityPerformPress(), "the switch box was not pressed")
      try Self.show(view, at: Self.afterTheImpulse)

      try #require(
        !(try Self.componentView(Self.buttonChildID, in: view)).isHidden,
        "the tap did not show the button child")
      let mergingAfter = Self.element(of: Self.mergingBoxID, in: view)
      #expect(mergingAfter?.accessibilityIdentifier() == "rc-native-button-\(Self.mergingBoxID)")
      #expect(mergingAfter === merging, "VoiceOver's element for the merging node was replaced")
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    // MARK: - 7: gestures stay attached and live

    @Test func aTappableComponentKeepsItsRecognizersAcrossADrawingChange() throws {
      let view = try Self.documentView(showing: Self.canvasBesideATappableBoxAndAText())
      let boxBefore = try Self.componentView(Self.tappableBoxID, in: view)
      let recognizersBefore = boxBefore.gestureRecognizers.map(ObjectIdentifier.init)
      try #require(
        boxBefore.gestureRecognizers.contains { $0 is NSClickGestureRecognizer },
        "the tappable box has no click recognizer")

      try Self.show(view, at: Self.insideTheImpulse)
      let boxAfter = try Self.componentView(Self.tappableBoxID, in: view)

      try #require(Self.canvasCount(in: view) > 0, "the frame inside the impulse draws nothing")
      #expect(boxAfter === boxBefore)
      #expect(boxAfter.gestureRecognizers.map(ObjectIdentifier.init) == recognizersBefore)
      #expect(boxAfter.gestureRecognizers.allSatisfy { $0.view === boxAfter })
    }

    @Test func pressingTheTappableComponentAfterADrawingChangeRunsItsAction() async throws {
      let events = EventLog()
      let view = try Self.documentView(
        showing: Self.canvasBesideATappableBoxAndAText(), events: events)
      try Self.show(view, at: Self.insideTheImpulse)
      try #require(Self.canvasCount(in: view) > 0, "the frame inside the impulse draws nothing")
      let element = try #require(Self.element(of: Self.tappableBoxID, in: view))

      let pressed = element.accessibilityPerformPress()

      #expect(pressed)
      try await waitUntil("the tap's host action is reported") {
        events.actionIDs.contains(Self.tapActionID)
      }
    }

    // MARK: - 8: a text keeps its view and its label

    @Test func aTextComponentKeepsItsViewAndLabelAcrossFrames() throws {
      let view = try Self.documentView(showing: Self.canvasBesideATappableBoxAndAText())
      let component = try Self.componentView(Self.textComponentID, in: view)
      let labelBefore = try #require(component.subviews.first { $0 is NSTextField })

      try Self.show(view, at: Self.insideTheImpulse)
      try Self.show(view, at: Self.afterTheImpulse)
      let componentAfter = try Self.componentView(Self.textComponentID, in: view)

      #expect(componentAfter === component)
      #expect(
        componentAfter.subviews.filter { $0 is NSTextField }.map(ObjectIdentifier.init) == [
          ObjectIdentifier(labelBefore)
        ])
    }

    // MARK: - Rebuilt helpers keep paint order and follow every frame

    /// The image component drawing a second bitmap inside the impulse, beside a child box.
    static func imageDrawingASecondBitmapBesideAChild() throws -> Data {
      try imageComponent(scaleType: NativeSwiftImageScaleType.fit) { wire in
        impulse(into: wire) { wire in
          drawBitmap(into: wire, destination: impulseRect, scaleType: NativeSwiftImageScaleType.fit)
        }
        box(into: wire, id: innerBoxID, side: innerBoxSide)
      }
    }

    @Test func rebuiltImageViewsStayBehindTheImageComponentsChildren() throws {
      let view = try Self.documentView(showing: try Self.imageDrawingASecondBitmapBesideAChild())

      try Self.show(view, at: Self.insideTheImpulse)
      let component = try Self.componentView(Self.imageComponentID, in: view)
      let child = try Self.componentView(Self.innerBoxID, in: view)
      let imageViews = Self.imageViews(in: component)

      try #require(child.superview === component, "the child box is not the image's child")
      try #require(imageViews.count == 2, "image views inside the impulse: \(imageViews.count)")
      let childIndex = try #require(component.subviews.firstIndex { $0 === child })
      #expect(
        imageViews.allSatisfy { image in
          component.subviews.firstIndex { $0 === image }.map { $0 < childIndex } ?? false
        }, "an image view is over the child")
    }

    /// The text the described bitmap announces.
    static let bitmapDescription = "Red square"
    static let bitmapDescriptionTextID = 51

    /// The image component drawing a second, described bitmap in the first window and the same
    /// bitmap undescribed in the second, so both frames draw two bitmaps.
    static func imageDrawingADescribedThenAnUndescribedBitmap() throws -> Data {
      try imageComponent(scaleType: NativeSwiftImageScaleType.fit) { wire in
        wire.u8(NativeSwiftWireOpcode.dataText).int(bitmapDescriptionTextID)
          .utf8(bitmapDescription)
        impulse(into: wire) { wire in
          let wholeBitmap: [Float] = [0, 0, Float(bitmapSide), Float(bitmapSide)]
          wire.u8(NativeSwiftWireOpcode.drawBitmapScaled).int(bitmapID)
          for edge in wholeBitmap + impulseRect { wire.float(edge) }
          wire.int(NativeSwiftImageScaleType.fit).float(1).int(bitmapDescriptionTextID)
        }
        impulse(into: wire, startingAt: secondImpulseStart) { wire in
          drawBitmap(into: wire, destination: impulseRect, scaleType: NativeSwiftImageScaleType.fit)
        }
      }
    }

    @Test func aBitmapThatLosesItsDescriptionIsNoLongerAnnounced() throws {
      let view = try Self.documentView(
        showing: try Self.imageDrawingADescribedThenAnUndescribedBitmap())
      try Self.show(view, at: Self.insideTheImpulse)
      let describedFrame = Self.imageViews(
        in: try Self.componentView(Self.imageComponentID, in: view))
      try #require(
        describedFrame.contains { $0.accessibilityLabel() == Self.bitmapDescription },
        "the first window's bitmap is not described")

      try Self.show(view, at: Self.insideTheSecondImpulse)
      let undescribedFrame = Self.imageViews(
        in: try Self.componentView(Self.imageComponentID, in: view))

      #expect(undescribedFrame.count == describedFrame.count)
      #expect(!undescribedFrame.contains { $0.accessibilityLabel() == Self.bitmapDescription })
    }

    @Test func anImageComponentDropsTheImageViewOfABitmapItNoLongerDraws() throws {
      let view = try Self.documentView(showing: try Self.imageDrawingASecondBitmapInTheImpulse())
      try Self.show(view, at: Self.insideTheImpulse)
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.afterTheImpulse)
      let component = try Self.componentView(Self.imageComponentID, in: view)

      #expect(Self.imageViews(in: component).count == 1)
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    /// The image component drawing a rectangle, not a bitmap, inside the impulse.
    static func imageDrawingARectangleInTheImpulse() throws -> Data {
      try imageComponent(scaleType: NativeSwiftImageScaleType.fit) { wire in
        impulse(into: wire, drawing: drawImpulseRect)
      }
    }

    @Test func aCanvasAddedToAnImageComponentIsBehindItsImage() throws {
      let view = try Self.documentView(showing: try Self.imageDrawingARectangleInTheImpulse())

      try Self.show(view, at: Self.insideTheImpulse)
      let component = try Self.componentView(Self.imageComponentID, in: view)
      let canvasIndex = try #require(
        component.subviews.firstIndex { $0 is NativeMacCanvasView }, "the rectangle is not shown")
      let imageIndex = try #require(
        component.subviews.firstIndex { $0 is NSImageView }, "the bitmap is not shown")

      #expect(canvasIndex < imageIndex)
    }

    /// A box drawing a rectangle in both impulse windows and nothing between them.
    static func boxDrawingInTwoWindows() -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.beginRoot()
      box(
        into: wire, id: outerBoxID, side: boxSide,
        contents: { wire in
          impulse(into: wire, drawing: drawImpulseRect)
          impulse(into: wire, startingAt: secondImpulseStart, drawing: drawImpulseRect)
        })
      wire.end()
      return wire.data
    }

    @Test func aCanvasComesBackWhenDrawingReturns() throws {
      let view = try Self.documentView(showing: Self.boxDrawingInTwoWindows())
      try Self.show(view, at: Self.insideTheImpulse)
      try #require(Self.canvasCount(in: view) == 1, "the first window draws nothing")
      try Self.show(view, at: Self.afterTheImpulse)
      try #require(Self.canvasCount(in: view) == 0, "the gap between the windows draws")
      let viewsBefore = try Self.componentViews(in: view)

      try Self.show(view, at: Self.insideTheSecondImpulse)

      #expect(Self.canvasCount(in: view) == 1)
      #expect(try Self.componentViews(in: view) == viewsBefore)
    }

    /// A text component that also draws a rectangle inside the impulse.
    static func textDrawingARectangleInTheImpulse() -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.u8(NativeSwiftWireOpcode.dataText).int(labelTextID).utf8(label)
      wire.beginRoot()
      wire.u8(NativeSwiftWireOpcode.layoutText).int(textComponentID)
        .int(NativeTestWire.noAnimationID).int(labelTextID).int(NativeTestDocuments.opaqueBlack)
      // Style, weight, family (the default), alignment, overflow, maximum lines.
      wire.float(textSize).int(NativeSwiftFontStyle.normal).float(textWeight).int(defaultFontFamily)
        .int(NativeSwiftTextAlignment.left.rawValue).int(NativeSwiftTextOverflow.clip)
        .int(oneLine)
      impulse(into: wire, drawing: drawImpulseRect)
      // Closes the text component and the root.
      wire.end(2)
      return wire.data
    }

    @Test func aCanvasAddedToATextComponentIsBehindItsLabel() throws {
      let view = try Self.documentView(showing: Self.textDrawingARectangleInTheImpulse())

      try Self.show(view, at: Self.insideTheImpulse)
      let component = try Self.componentView(Self.textComponentID, in: view)
      let canvasIndex = try #require(
        component.subviews.firstIndex { $0 is NativeMacCanvasView }, "the rectangle is not shown")
      let labelIndex = try #require(
        component.subviews.firstIndex { $0 is NSTextField }, "the text is not shown")

      #expect(canvasIndex < labelIndex)
    }
  }
#endif
