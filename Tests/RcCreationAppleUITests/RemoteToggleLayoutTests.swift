#if os(macOS)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import RcNativePlayerUIKit
  import Testing

  /// What a `RemoteToggle` draws for its label, rendered by the AppKit player.
  @Suite @MainActor struct RemoteToggleLayoutTests {
    /// Wider than the track and its 12-point gap, so the label has leftover width to fill.
    private static let toggleWidth = 160.0
    /// The iOS minimum touch target height (HIG "Layout"), taller than the 31-point track.
    private static let toggleHeight = 44.0
    /// A fixed capture scale, so the pixels do not depend on the display the test runs on. At 2,
    /// the label's centred offset in the 31-point track row (10.5 points) is a whole pixel.
    private static let captureDensity = 2.0
    /// A label view much narrower than the leftover width.
    private static let labelSize = CGSize(width: 20, height: 10)
    /// How much one channel must exceed the others for a pixel to count as that colour; the off
    /// track's grey and the white knob stay below it.
    private static let dominantChannelMargin: CGFloat = 0.3
    /// Only nearly opaque pixels count, so a blended edge does not widen the bounds.
    private static let opaqueAlpha: CGFloat = 0.9
    /// Pure red and green label views; the toggle stays off, so no green track is drawn.
    private static let red: UInt32 = 0xFF0000
    private static let green: UInt32 = 0x00FF00

    /// A fixed-size label keeps its size in a wider row, and a second label view sits below the
    /// first at the same leading edge.
    @Test(arguments: [false, true])
    func fixedLabelKeepsItsSizeInAWiderToggle(secondView: Bool) throws {
      let labelWidth = RemoteFloat(Self.labelSize.width)
      let labelHeight = RemoteFloat(Self.labelSize.height)
      let document = RemoteDocument(width: Self.toggleWidth, height: Self.toggleHeight) {
        RemoteToggle(isOn: RemoteBinding(RemoteVariable("enabled", default: false))) {
          RemoteColor.hex(Self.red).frame(width: labelWidth, height: labelHeight)
          if secondView {
            RemoteColor.hex(Self.green).frame(width: labelWidth, height: labelHeight)
          }
        }
      }

      let png = try NativeAppKitWindowController.renderPNG(
        data: document.encodedData(), pixelWidth: Int(Self.toggleWidth * Self.captureDensity),
        pixelHeight: Int(Self.toggleHeight * Self.captureDensity), density: Self.captureDensity)
      let image = try #require(NSBitmapImageRep(data: png))
      let red = try #require(
        bounds(in: image) { dominant($0.redComponent, $0.greenComponent, $0.blueComponent) })

      #expect(
        red.size
          == CGSize(
            width: Self.labelSize.width * Self.captureDensity,
            height: Self.labelSize.height * Self.captureDensity))
      if secondView {
        let green = try #require(
          bounds(in: image) { dominant($0.greenComponent, $0.redComponent, $0.blueComponent) })
        #expect(green.size == red.size)
        #expect(green.minX == red.minX)
        #expect(green.minY >= red.maxY)
      }
    }

    /// Whether `channel` exceeds both `others` by ``dominantChannelMargin``.
    private func dominant(_ channel: CGFloat, _ other: CGFloat, _ another: CGFloat) -> Bool {
      channel - max(other, another) > Self.dominantChannelMargin
    }

    /// The bounding box, in pixels, of the opaque pixels `matches` accepts.
    private func bounds(in image: NSBitmapImageRep, matches: (NSColor) -> Bool) -> CGRect? {
      var bounds = CGRect.null
      for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
          guard let pixel = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
            pixel.alphaComponent > Self.opaqueAlpha, matches(pixel)
          else { continue }
          bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
      return bounds.isNull ? nil : bounds
    }
  }
#endif
