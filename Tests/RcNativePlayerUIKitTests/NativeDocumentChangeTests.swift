#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A new document shown in the previous one's views shows what a freshly built view shows: none
  /// of the previous document's state survives, as AndroidX builds a new component tree for each
  /// document it loads.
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
    /// The URL a cached bitmap is declared with.
    static let bitmapURL = "https://example.invalid/red.png"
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

    /// How the documents below declare their ``Identity/bitmapID`` bitmap.
    enum BitmapDeclaration {
      /// The red PNG inline: each document decodes its own image.
      case inline
      /// ``bitmapURL``: the player's image cache hands every document the same image.
      case url
    }

    /// A ``Identity/boxSide`` canvas drawing ``Identity/bitmapID`` over its whole area; when
    /// `writesGreen`, the root first draws opaque green into that bitmap.
    static func canvasReadingTheBitmap(
      declaredAs declaration: BitmapDeclaration, writesGreen: Bool
    ) throws -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      switch declaration {
      case .inline:
        wire.inlinePNG(
          id: Identity.bitmapID, try Identity.redPNG(), width: Identity.bitmapSide,
          height: Identity.bitmapSide)
      case .url:
        wire.urlBitmap(
          id: Identity.bitmapID, bitmapURL, width: Identity.bitmapSide,
          height: Identity.bitmapSide)
      }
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

    // MARK: - Helpers

    /// The custom-component registry every document view and update here shares: an update with
    /// another registry is refused.
    static let registry = RemoteComposeNativeCustomComponentRegistry()

    /// A document view showing `data`'s first frame, with its images resolved through `cache`.
    static func documentView(showing data: Data, cache: NativeImageCache) async throws
      -> NativeDocumentView
    {
      let document = try await Identity.firstFrameModel(of: data)
      let view = NativeDocumentView(
        document: document, resources: try resourceStore(of: document, cache: cache),
        customComponents: registry, onGesture: { _, _, _ in }, onClickArea: { _, _ in },
        onCustomReturn: { _, _, _ in }, onScrollLayout: { _ in true },
        onAccessibilityElementsChange: {})
      view.frame = CGRect(x: 0, y: 0, width: Identity.documentSide, height: Identity.documentSide)
      view.layoutIfNeeded()
      return view
    }

    /// Shows `data`'s first frame in `view` as a new document, as the player does for new bytes.
    static func show(_ data: Data, in view: NativeDocumentView, cache: NativeImageCache)
      async throws -> Bool
    {
      let document = try await Identity.firstFrameModel(of: data)
      let accepted = view.update(
        document: document, resources: try resourceStore(of: document, cache: cache),
        customComponents: registry, sessionChanged: true)
      view.layoutIfNeeded()
      return accepted
    }

    /// A resource store resolving `model`'s images through `cache`, which already holds the red
    /// bitmap for ``bitmapURL``.
    static func resourceStore(of model: NativeDocument, cache: NativeImageCache) throws
      -> NativeResourceStore
    {
      try NativeResourceStore(
        resources: model.images, fonts: model.fonts, limits: .default, cache: cache)
    }

    /// An image cache holding the red bitmap under ``bitmapURL``, as the player's cache does once a
    /// document has resolved it.
    static func cacheHoldingTheRedBitmap() throws -> NativeImageCache {
      let cache = NativeImageCache(countLimit: 1, totalCostLimit: .max)
      let image = try #require(UIImage(data: try Identity.redPNG()))
      cache.insert(
        image,
        for: RemoteComposeNativeResourceRequest(
          id: Identity.bitmapID, reference: bitmapURL, declaredWidth: Identity.bitmapSide,
          declaredHeight: Identity.bitmapSide, type: NativeSwiftBitmapType.pngARGB8888,
          encoding: NativeSwiftBitmapEncoding.url))
      return cache
    }

    /// The canvas drawn inside the reading canvas component.
    static func readingCanvas(in view: NativeDocumentView) throws -> NativeCanvasView {
      let component = try Identity.componentView(readingCanvasID, in: view)
      return try #require(
        Identity.componentViewList(in: component).lazy.flatMap(\.subviews)
          .compactMap { $0 as? NativeCanvasView }.first)
    }

    /// Draws every canvas in `view` back to front, as a display pass does, so the root's
    /// `DrawToBitmap` runs before the reading canvas reads the bitmap.
    static func drawCanvases(in view: NativeDocumentView) {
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

    // MARK: - Offscreen bitmaps

    @Test func aNewDocumentReadsItsOwnBitmapNotOneThePreviousDocumentDrewInto() async throws {
      let cache = try Self.cacheHoldingTheRedBitmap()
      let view = try await Self.documentView(
        showing: Self.canvasReadingTheBitmap(declaredAs: .inline, writesGreen: true), cache: cache)
      Self.drawCanvases(in: view)

      let accepted = try await Self.show(
        Self.canvasReadingTheBitmap(declaredAs: .inline, writesGreen: false), in: view,
        cache: cache)

      #expect(accepted)
      #expect(try Self.firstPixel(of: Self.readingCanvas(in: view)) == Self.redPixel)
    }

    @Test func aNewDocumentRedrawsACanvasWhoseCommandsAndImageAreUnchanged() async throws {
      let cache = try Self.cacheHoldingTheRedBitmap()
      let view = try await Self.documentView(
        showing: Self.canvasReadingTheBitmap(declaredAs: .url, writesGreen: true), cache: cache)
      Self.drawCanvases(in: view)
      let canvas = try Self.readingCanvas(in: view)
      try #require(!canvas.layer.needsDisplay(), "the first document's canvas was not drawn")

      let accepted = try await Self.show(
        Self.canvasReadingTheBitmap(declaredAs: .url, writesGreen: false), in: view, cache: cache)

      #expect(accepted)
      #expect(try Self.readingCanvas(in: view) === canvas)
      #expect(canvas.layer.needsDisplay(), "the canvas keeps the first document's pixels")
    }

    // MARK: - Custom components

    @Test func aNewDocumentGetsANewHostViewForASameConfigCustomComponent() async throws {
      var dismantledConfigs: [String] = []
      let registry = RemoteComposeNativeCustomComponentRegistry()
      registry.register(
        Identity.firstConfig, makeUIView: { _ in UIView() },
        dismantleUIView: { _ in dismantledConfigs.append(Identity.firstConfig) })
      let bytes = Identity.customComponent(config: Identity.firstConfig)
      let view = try await Identity.documentView(showing: bytes, customComponents: registry)
      let component = try Identity.componentView(Identity.customComponentID, in: view)
      let hostViewBefore = try #require(
        component.subviews.first { $0 is NativeCustomComponentView })

      let accepted = try await Identity.update(view, toBytes: bytes, customComponents: registry)
      let hostViews = component.subviews.filter { $0 is NativeCustomComponentView }

      #expect(accepted)
      #expect(try Identity.componentView(Identity.customComponentID, in: view) === component)
      #expect(hostViews.count == 1 && hostViews.first !== hostViewBefore)
      #expect(dismantledConfigs == [Identity.firstConfig])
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
