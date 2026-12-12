#if os(macOS)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import RcNativePlayerUIKit
  import Testing

  @Suite @MainActor struct RemoteToggleLayoutTests {
    @Test(arguments: [false, true])
    func fixedLabelKeepsItsWidthInAWiderToggle(multipleViews: Bool) throws {
      let toggleWidth = 160
      let labelWidth = 20
      let labelHeight = 10
      let isOn = RemoteVariable("Enabled", default: false)
      let document = RemoteDocument(width: Double(toggleWidth), height: 44) {
        RemoteToggle(isOn: RemoteBinding(isOn)) {
          RemoteColor.fixed(.hex(0xFF0000))
            .frame(width: RemoteFloat(labelWidth), height: RemoteFloat(labelHeight))
          if multipleViews {
            RemoteColor.fixed(.hex(0x00FF00))
              .frame(width: RemoteFloat(labelWidth), height: RemoteFloat(labelHeight))
          }
        }
      }
      let png = try NativeAppKitWindowController.renderPNG(data: document.encodedData())
      let image = try #require(NSBitmapImageRep(data: png))
      let red = try #require(
        coloredBounds(in: image) {
          $0.redComponent - max($0.greenComponent, $0.blueComponent) > 0.3
        })
      let scale = image.pixelsWide / toggleWidth

      #expect(red.width == CGFloat(labelWidth * scale))
      #expect(red.height == CGFloat(labelHeight * scale))
      if multipleViews {
        let green = try #require(
          coloredBounds(in: image) {
            $0.greenComponent - max($0.redComponent, $0.blueComponent) > 0.3
          })
        #expect(green.width == red.width)
        #expect(red.minX == green.minX)
        #expect(red.intersection(green).isEmpty)
      }
    }

    private func coloredBounds(in image: NSBitmapImageRep, matches: (NSColor) -> Bool) -> CGRect? {
      var bounds = CGRect.null
      for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
          guard let pixel = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
            pixel.alphaComponent > 0.9, matches(pixel)
          else { continue }
          bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
      return bounds.isNull ? nil : bounds
    }
  }
#endif
