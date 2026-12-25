#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcNativePlayerUIKit
  import SwiftUI
  import Testing

  /// The document and picture every frame-alignment scene is drawn on, in points.
  enum FrameCanvas {
    static let width = 200.0
    static let height = 120.0
    static let pixelsPerPoint = 2.0
    static let pixelWidth = Int(width * pixelsPerPoint)
    static let pixelHeight = Int(height * pixelsPerPoint)
    /// One pixel, for antialiased edges of coloured boxes.
    static let boxTolerance = 1.0 / pixelsPerPoint
    /// How far text ink differs between the renderers' text metrics.
    static let textTolerance = 1.5
    static let fontSize = 20.0
  }

  /// The pure colours that tell the parts of a scene apart.
  enum Paint: String, CaseIterable {
    case red, green, blue

    private var rgb: UInt32 {
      switch self {
      case .red: 0xFF0000
      case .green: 0x00FF00
      case .blue: 0x0000FF
      }
    }

    var remote: RemoteColor { RemoteColor(.hex(rgb)) }

    var swiftUI: Color {
      Color(
        .sRGB, red: self == .red ? 1 : 0, green: self == .green ? 1 : 0,
        blue: self == .blue ? 1 : 0)
    }
  }

  /// Where one paint's pixels are in a rendered scene.
  struct PaintedPixels {
    var minX = Int.max
    var minY = Int.max
    var maxX = -1
    var maxY = -1
    var rows = [Bool](repeating: false, count: FrameCanvas.pixelHeight)
  }

  /// A rendered scene, scanned once for each paint's pixels.
  struct ScenePicture {
    /// A channel above this is on, and one below its complement is off.
    private static let onChannel: UInt8 = 153
    private static let offChannel = UInt8.max - onChannel
    private static let bytesPerPixel = 4

    private var painted = Paint.allCases.map { _ in PaintedPixels() }

    init(_ image: CGImage) throws {
      let width = FrameCanvas.pixelWidth
      let height = FrameCanvas.pixelHeight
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
      // Pointer loops: the suite runs unoptimized, over hundreds of pictures.
      bytes.withUnsafeBufferPointer { pixels in
        var offset = 0
        var y = 0
        while y < height {
          var x = 0
          while x < width {
            let red = pixels[offset]
            let green = pixels[offset + 1]
            let blue = pixels[offset + 2]
            var paint = -1
            if red > Self.onChannel {
              if green < Self.offChannel && blue < Self.offChannel { paint = 0 }
            } else if green > Self.onChannel {
              if red < Self.offChannel && blue < Self.offChannel { paint = 1 }
            } else if blue > Self.onChannel {
              if red < Self.offChannel && green < Self.offChannel { paint = 2 }
            }
            if paint >= 0 {
              if x < painted[paint].minX { painted[paint].minX = x }
              if x > painted[paint].maxX { painted[paint].maxX = x }
              if y < painted[paint].minY { painted[paint].minY = y }
              painted[paint].maxY = y
              painted[paint].rows[y] = true
            }
            offset += Self.bytesPerPixel
            x += 1
          }
          y += 1
        }
      }
    }

    private func pixels(of paint: Paint) -> PaintedPixels {
      switch paint {
      case .red: painted[0]
      case .green: painted[1]
      case .blue: painted[2]
      }
    }

    /// The bounding box of `paint`'s pixels in points, `nil` when there are none.
    func bounds(of paint: Paint) -> CGRect? {
      let found = pixels(of: paint)
      guard found.maxX >= 0 else { return nil }

      let scale = FrameCanvas.pixelsPerPoint
      return CGRect(
        x: Double(found.minX) / scale, y: Double(found.minY) / scale,
        width: Double(found.maxX - found.minX + 1) / scale,
        height: Double(found.maxY - found.minY + 1) / scale)
    }

    /// The number of separate horizontal bands of `paint`, such as lines of text.
    func bands(of paint: Paint) -> Int {
      let rows = pixels(of: paint).rows
      return rows.indices.filter { rows[$0] && ($0 == 0 || !rows[$0 - 1]) }.count
    }
  }

  func remoteDocument(@RemoteViewBuilder _ content: () -> some RemoteView) -> RemoteDocument {
    RemoteDocument(
      width: FrameCanvas.width, height: FrameCanvas.height,
      displayScale: FrameCanvas.pixelsPerPoint, content: content)
  }

  /// The AppKit player's picture of `content`.
  @MainActor func remotePicture(
    namedValues: [String: RemoteComposeNativeNamedValue] = [:],
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws -> ScenePicture {
    let png = try NativeAppKitWindowController.renderPNG(
      data: remoteDocument(content).encodedData(), pixelWidth: FrameCanvas.pixelWidth,
      pixelHeight: FrameCanvas.pixelHeight, density: 1, namedValues: namedValues)
    let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
    return try ScenePicture(image)
  }

  /// SwiftUI's picture of `view`, from the canvas's top leading corner.
  @available(macOS 13, *)
  @MainActor func swiftUIPicture(@ViewBuilder _ view: () -> some View) throws -> ScenePicture {
    let renderer = ImageRenderer(
      content: view().frame(
        width: FrameCanvas.width, height: FrameCanvas.height, alignment: .topLeading))
    renderer.scale = FrameCanvas.pixelsPerPoint
    return try ScenePicture(try #require(renderer.cgImage))
  }

  func isSame(_ first: CGRect?, _ second: CGRect?, within tolerance: Double) -> Bool {
    guard let first, let second else { return first == nil && second == nil }

    return abs(first.minX - second.minX) <= tolerance && abs(first.minY - second.minY) <= tolerance
      && abs(first.maxX - second.maxX) <= tolerance && abs(first.maxY - second.maxY) <= tolerance
  }

  /// Each paint in `paints` covers the same box in both pictures.
  func expectSameBoxes(
    _ ours: ScenePicture, _ expected: ScenePicture, _ paints: [Paint],
    within tolerance: Double = FrameCanvas.boxTolerance,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    for paint in paints {
      let box = ours.bounds(of: paint)
      let expectedBox = expected.bounds(of: paint)
      #expect(
        isSame(box, expectedBox, within: tolerance),
        "\(paint): ours \(describe(box)), expected \(describe(expectedBox))",
        sourceLocation: sourceLocation)
    }
  }

  func describe(_ box: CGRect?) -> String {
    guard let box else { return "nothing" }

    return "\(box.minX),\(box.minY) \(box.width)x\(box.height)"
  }

  /// One of the nine alignments, in both libraries.
  struct FrameAlignmentCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let remote: RemoteAlignment
    let swiftUI: Alignment
    /// The share of the free width before the child: 0, 0.5 or 1.
    let horizontalShare: Double
    /// The share of the free height above the child.
    let verticalShare: Double

    static let all: [FrameAlignmentCase] = [
      .init("topLeading", .topLeading, .topLeading, 0, 0),
      .init("top", .top, .top, 0.5, 0),
      .init("topTrailing", .topTrailing, .topTrailing, 1, 0),
      .init("leading", .leading, .leading, 0, 0.5),
      .init("center", .center, .center, 0.5, 0.5),
      .init("trailing", .trailing, .trailing, 1, 0.5),
      .init("bottomLeading", .bottomLeading, .bottomLeading, 0, 1),
      .init("bottom", .bottom, .bottom, 0.5, 1),
      .init("bottomTrailing", .bottomTrailing, .bottomTrailing, 1, 1),
    ]

    private init(
      _ name: String, _ remote: RemoteAlignment, _ swiftUI: Alignment,
      _ horizontalShare: Double, _ verticalShare: Double
    ) {
      testDescription = name
      self.remote = remote
      self.swiftUI = swiftUI
      self.horizontalShare = horizontalShare
      self.verticalShare = verticalShare
    }
  }
#endif
