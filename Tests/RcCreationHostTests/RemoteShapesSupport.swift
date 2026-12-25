#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcNativePlayerUIKit
  import SwiftUI
  import Testing

  /// The document and picture a shape scene is drawn on, in points.
  struct ShapeStage {
    var width = 100.0
    var height = 60.0
    var scale = 2.0

    var pixelWidth: Int { Int(width * scale) }
    var pixelHeight: Int { Int(height * scale) }

    /// Half a point for antialiasing, or one pixel where a pixel is wider than that.
    var edgeTolerance: Double { max(0.5, 1 / scale) }
  }

  /// The pure colours that tell the parts of a scene apart.
  enum ShapePaint: CaseIterable {
    case red, blue

    private var rgb: UInt32 {
      switch self {
      case .red: 0xFF0000
      case .blue: 0x0000FF
      }
    }

    var remote: RemoteColor { RemoteColor(.hex(rgb)) }

    var swiftUI: Color {
      Color(.sRGB, red: self == .red ? 1 : 0, green: 0, blue: self == .blue ? 1 : 0)
    }
  }

  /// Where one paint's pixels are, and how many square points they cover.
  struct PaintedShape: CustomStringConvertible {
    let bounds: CGRect
    let area: Double
    /// How far its strongest pixel's colour stands out, out of 255: its opacity over white.
    let peak: Int

    var description: String {
      "\(bounds.minX),\(bounds.minY) \(bounds.width)x\(bounds.height) area \(area) peak \(peak)"
    }
  }

  struct ShapePicture {
    private static let bytesPerPixel = 4
    /// The weakest colour counted as paint, so that an empty picture has none.
    private static let faintestPaint = 32

    private var shapes: [ShapePaint: PaintedShape] = [:]

    /// A pixel is painted when its colour is over half the strongest one of its paint, which
    /// holds for a dimmed style and for a clear or a white background.
    init(_ image: CGImage, scale: Double) throws {
      let width = image.width
      let height = image.height
      var bytes = [UInt8](repeating: 0, count: width * height * Self.bytesPerPixel)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * Self.bytesPerPixel, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }

      for paint in ShapePaint.allCases {
        let channel = paint == .red ? 0 : 2
        let strengths = (0..<width * height).map { pixel in
          let offset = pixel * Self.bytesPerPixel
          let others = max(bytes[offset + 1], bytes[offset + 2 - channel])
          return Int(bytes[offset + channel]) - Int(others)
        }
        let peak = strengths.max() ?? 0
        guard peak >= Self.faintestPaint else { continue }
        var columns = (min: width, max: -1)
        var rows = (min: height, max: -1)
        var count = 0
        for (pixel, strength) in strengths.enumerated() where strength > peak / 2 {
          columns = (min(columns.min, pixel % width), max(columns.max, pixel % width))
          rows = (min(rows.min, pixel / width), max(rows.max, pixel / width))
          count += 1
        }
        shapes[paint] = PaintedShape(
          bounds: CGRect(
            x: Double(columns.min) / scale, y: Double(rows.min) / scale,
            width: Double(columns.max - columns.min + 1) / scale,
            height: Double(rows.max - rows.min + 1) / scale),
          area: Double(count) / (scale * scale), peak: peak)
      }
    }

    subscript(paint: ShapePaint) -> PaintedShape? { shapes[paint] }
  }

  func shapeDocument(
    _ stage: ShapeStage, @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(
      width: stage.width, height: stage.height, displayScale: stage.scale, content: content)
  }

  /// The AppKit player's picture of `content`.
  @MainActor func remoteShapePicture(
    _ stage: ShapeStage = ShapeStage(),
    namedValues: [String: RemoteComposeNativeNamedValue] = [:],
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws -> ShapePicture {
    let png = try NativeAppKitWindowController.renderPNG(
      data: shapeDocument(stage, content).encodedData(), pixelWidth: stage.pixelWidth,
      pixelHeight: stage.pixelHeight, density: 1, namedValues: namedValues)
    let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
    return try ShapePicture(image, scale: stage.scale)
  }

  /// SwiftUI's picture of `view`, from the stage's top leading corner.
  @available(macOS 14, *)
  @MainActor func swiftUIShapePicture(
    _ stage: ShapeStage = ShapeStage(), @ViewBuilder _ view: () -> some View
  ) throws -> ShapePicture {
    // Opaque: `ImageRenderer` leaves the previous picture's pixels where nothing is drawn.
    let renderer = ImageRenderer(
      content: view()
        .frame(width: stage.width, height: stage.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light))
    renderer.scale = stage.scale
    return try ShapePicture(try #require(renderer.cgImage), scale: stage.scale)
  }

  func isSameBox(_ first: CGRect?, _ second: CGRect?, within tolerance: Double) -> Bool {
    guard let first, let second else { return first == nil && second == nil }

    return abs(first.minX - second.minX) <= tolerance && abs(first.minY - second.minY) <= tolerance
      && abs(first.maxX - second.maxX) <= tolerance && abs(first.maxY - second.maxY) <= tolerance
  }

  /// How many click recognizers attempt a press at `point`, as `NativeNestedClickTests` asks
  /// them: a window that is not on screen recognizes no gestures.
  @MainActor func shapeTapReceivers(
    at point: CGPoint, _ stage: ShapeStage = ShapeStage(),
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws -> Int {
    let player = try NativeAppKitWindowController.makeView(
      data: shapeDocument(stage, content).encodedData(), onEvent: { _ in })
    let frame = NSRect(x: 0, y: 0, width: stage.pixelWidth, height: stage.pixelHeight)
    let window = NSWindow(
      contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = player
    player.frame = frame
    player.layoutSubtreeIfNeeded()
    defer {
      window.contentView = nil
      window.close()
    }
    let inPlayer = CGPoint(x: point.x * stage.scale, y: point.y * stage.scale)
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
#endif
