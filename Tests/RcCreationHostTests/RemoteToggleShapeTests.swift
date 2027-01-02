#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import RcNativePlayerTestDocuments
  import RcNativePlayerUIKit
  import Testing

  /// The switch has SwiftUI's shape: a capsule of 51 × 31 points with a round knob of 27, 2 points
  /// from its edges.
  @MainActor @Suite(.serialized) struct RemoteToggleShapeTests {
    private static let trackSize = CGSize(width: 51, height: 31)
    private static let knobSide = 27.0
    private static let knobGap = 2.0

    @Test(arguments: [true, false])
    func theTrackIsAWholeCapsule(isOn: Bool) throws {
      let toggle = try TogglePicture(isOn: isOn)
      let track = try Self.track(in: toggle)

      let misplaced = toggle.pixels.points(in: toggle.canvas) { pixel, centre in
        let distance = track.distance(to: centre)
        return toggle.isPage(pixel)
          ? distance < -DrawnPixels.smoothedWidth : distance > DrawnPixels.smoothedWidth
      }

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }

    @Test(arguments: [true, false])
    func theKnobIsACircleWithAGapOnEverySide(isOn: Bool) throws {
      let toggle = try TogglePicture(isOn: isOn)
      let track = try Self.track(in: toggle).frame
      let gap = Self.knobGap * FrameCanvas.pixelsPerPoint
      let side = Self.knobSide * FrameCanvas.pixelsPerPoint
      let knob = RoundedShape(
        CGRect(
          x: isOn ? track.maxX - gap - side : track.minX + gap, y: track.minY + gap, width: side,
          height: side), radius: side / 2)

      let misplaced = toggle.pixels.points(in: toggle.canvas) { pixel, centre in
        let distance = knob.distance(to: centre)
        return toggle.isKnob(pixel)
          ? distance > DrawnPixels.smoothedWidth : distance < -DrawnPixels.smoothedWidth
      }

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }

    /// The capsule at the trailing edge of the row, as high as the row puts it.
    private static func track(in toggle: TogglePicture) throws -> RoundedShape {
      let top = try #require(
        toggle.pixels.points(in: toggle.canvas) { pixel, _ in !toggle.isPage(pixel) }
          .map { $0.y.rounded(.down) }.min())
      let size = trackSize.applying(
        CGAffineTransform(scaleX: FrameCanvas.pixelsPerPoint, y: FrameCanvas.pixelsPerPoint))
      return RoundedShape(
        CGRect(
          x: toggle.canvas.maxX - size.width, y: top, width: size.width, height: size.height),
        radius: size.height / 2)
    }
  }

  /// A switch without a title on a blue page, which neither its track nor its knob shows.
  private struct TogglePicture {
    let pixels: DrawnPixels
    let canvas = CGRect(x: 0, y: 0, width: FrameCanvas.pixelWidth, height: FrameCanvas.pixelHeight)

    @MainActor init(isOn: Bool) throws {
      let document = remoteDocument {
        RemoteZStack(alignment: .topLeading) {
          Paint.blue.remote
          RemoteToggle("", isOn: RemoteVariable("isOn", default: isOn))
        }
      }
      let png = try NativeAppKitWindowController.renderPNG(
        data: document.encodedData(), pixelWidth: FrameCanvas.pixelWidth,
        pixelHeight: FrameCanvas.pixelHeight, density: 1)
      pixels = try DrawnPixels(#require(NSBitmapImageRep(data: png)?.cgImage))
    }

    private static let page = DrawnPixels.Pixel(red: 0, green: 0, blue: 255, alpha: 255)
    private static let knob = DrawnPixels.Pixel(red: 255, green: 255, blue: 255, alpha: 255)
    /// Less than the fill of a switch that is off changes the page.
    private static let colorTolerance = 12

    func isPage(_ pixel: DrawnPixels.Pixel) -> Bool {
      pixel.difference(from: Self.page) <= Self.colorTolerance
    }

    func isKnob(_ pixel: DrawnPixels.Pixel) -> Bool {
      pixel.difference(from: Self.knob) <= Self.colorTolerance
    }
  }
#endif
