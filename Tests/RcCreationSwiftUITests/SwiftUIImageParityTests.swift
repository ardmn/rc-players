#if os(macOS) || os(iOS)
  import CoreGraphics
  import Foundation
  import ImageIO
  import RcCreationSwiftUI
  import RcWireOperations
  import SwiftUI
  import Testing
  import UniformTypeIdentifiers

  @MainActor
  @Suite struct SwiftUIImageParityTests {
    private let imageWidth = 28
    private let imageHeight = 12
    private let documentWidth = 100
    private let documentHeight = 80
    private let solidBlue = Color(red: 0, green: 0, blue: 1)

    @available(iOS 16, macOS 13, *)
    @Test func imageKeepsIntrinsicSizeInLargerFrame() async throws {
      let (bitmap, png) = try bitmap()
      let apple = Image(decorative: bitmap, scale: 1)
        .frame(width: 60, height: 40, alignment: .topLeading)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .frame(width: 60, height: 40, alignment: .topLeading)
      try await expectMatchingPaint(
        apple, remote, expected: CGRect(x: 0, y: 0, width: 28, height: 12))
    }

    @available(iOS 16, macOS 13, *)
    @Test func scalingWithoutResizableKeepsIntrinsicSize() async throws {
      let (bitmap, png) = try bitmap()
      let apple = Image(decorative: bitmap, scale: 1)
        .scaledToFit()
        .frame(width: 56, height: 40, alignment: .topLeading)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .scaledToFit()
        .frame(width: 56, height: 40, alignment: .topLeading)
      try await expectMatchingPaint(
        apple, remote, expected: CGRect(x: 0, y: 0, width: 28, height: 12))
    }

    @available(iOS 16, macOS 13, *)
    @Test func resizableImageStretchesToItsFrame() async throws {
      let (bitmap, png) = try bitmap()
      let frameWidth = 56
      let frameHeight = 40
      let apple = Image(decorative: bitmap, scale: 1)
        .resizable()
        .frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight), alignment: .topLeading)
      let image = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable()
      let remote = image.frame(
        width: CGFloat(frameWidth), height: CGFloat(frameHeight), alignment: .topLeading)
      try await expectMatchingPaint(
        apple, remote, expected: CGRect(x: 0, y: 0, width: frameWidth, height: frameHeight))

      let document = RemoteDocument(width: Double(frameWidth), height: Double(frameHeight)) {
        image
      }
      let wire = try WireDocument.load(from: document.encode())
      let scaleTypes = wire.operations.compactMap { operation -> Int32? in
        if case .imageLayout(let layout) = operation { return layout.scaleType }
        return nil
      }
      #expect(scaleTypes == [ImageLayout.scaleFillBounds])
    }

    @available(iOS 16, macOS 13, *)
    @Test func resizableImagePaintFitsInACenteredFrame() async throws {
      let (bitmap, png) = try bitmap()
      let frameWidth = 56
      let frameHeight = 40
      let expected = CGRect(x: 0, y: 8, width: 56, height: 24)
      let apple = Image(decorative: bitmap, scale: 1)
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight))
      let image = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable()
      try await expectMatchingPaint(
        apple,
        image.aspectRatio(contentMode: .fit)
          .frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight)), expected: expected)
      try await expectMatchingPaint(
        apple, image.scaledToFit().frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight)),
        expected: expected)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: [CGSize(width: 56, height: 40), CGSize(width: 70, height: 18)])
    func aspectFitBackgroundUsesTheFittedBounds(frame: CGSize) async throws {
      let (bitmap, png) = try bitmap()
      let apple = Image(decorative: bitmap, scale: 1)
        .resizable()
        .scaledToFit()
        .background(solidBlue)
        .frame(width: frame.width, height: frame.height)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable()
        .scaledToFit()
        .background(RemoteColor(red: 0, green: 0, blue: 1))
        .frame(width: frame.width, height: frame.height)
      let scale = min(frame.width / CGFloat(imageWidth), frame.height / CGFloat(imageHeight))
      let fitted = CGSize(width: CGFloat(imageWidth) * scale, height: CGFloat(imageHeight) * scale)
      try await expectMatchingPaint(
        apple, remote,
        expected: CGRect(
          x: (frame.width - fitted.width) / 2, y: (frame.height - fitted.height) / 2,
          width: fitted.width, height: fitted.height),
        blue: .null, fixture: "image-aspect-fit-\(Int(frame.width))")
    }

    @available(iOS 16, macOS 13, *)
    @Test func aspectFitRespectsPaddingInsideTheKnownFrame() async throws {
      let (bitmap, png) = try bitmap()
      let inset: CGFloat = 4
      let frame = CGSize(width: 64, height: 48)
      let apple = Image(decorative: bitmap, scale: 1)
        .resizable().scaledToFit().background(solidBlue).padding(inset)
        .frame(width: frame.width, height: frame.height)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable().scaledToFit().background(RemoteColor(red: 0, green: 0, blue: 1)).padding(inset)
        .frame(width: frame.width, height: frame.height)
      try await expectMatchingPaint(
        apple, remote, expected: CGRect(x: inset, y: 12, width: 56, height: 24),
        blue: .null, fixture: "image-aspect-fit-padding")
    }

    @Test(arguments: [false, true])
    func aspectFitPreservesLegacyFractionalFrameSizing(legacyIsOutside: Bool) throws {
      let (_, png) = try bitmap()
      let widthFraction = 0.5
      let image = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable().scaledToFit()
      let document = RemoteDocument(width: Double(documentWidth), height: Double(documentHeight)) {
        if legacyIsOutside {
          image.frame(width: 56, height: 40, alignment: .topLeading)
            .frame(maxWidth: .fraction(widthFraction))
        } else {
          image.frame(maxWidth: .fraction(widthFraction))
            .frame(width: 56, height: 40, alignment: .topLeading)
        }
      }
      let operations = try WireDocument.load(from: document.encode()).operations
      let imageIndex = try #require(operations.firstIndex { $0.opCode == .imageLayout })
      let modifiers = operations.dropFirst(imageIndex + 1).prefix { $0.opCode != .layoutContent }
      #expect(
        operations.contains(
          .widthModifierOperation(
            WidthModifierOperation(type: WidthModifierOperation.fill, value: Float(widthFraction))))
      )
      #expect(
        modifiers.contains(
          .heightModifierOperation(
            HeightModifierOperation(type: HeightModifierOperation.fill, value: 1))))
    }

    @Test func repeatedResizablePreservesSelectedBitmapScaling() throws {
      let (_, png) = try bitmap()
      let image = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .resizable()
        .scaledToFit()
        .resizable()
      let document = RemoteDocument(width: Double(documentWidth), height: Double(documentHeight)) {
        image
      }
      let wire = try WireDocument.load(from: document.encode())
      let mode = try #require(
        wire.operations.compactMap { operation -> Int32? in
          if case .imageLayout(let layout) = operation { return layout.scaleType }
          return nil
        }.first)
      #expect(mode == ImageLayout.scaleFit)
    }

    private func bitmap() throws -> (CGImage, [UInt8]) {
      let context = try #require(
        CGContext(
          data: nil, width: imageWidth, height: imageHeight, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
      let image = try #require(context.makeImage())
      let bytes = NSMutableData()
      let png = try #require(
        CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(png, image, nil)
      try #require(CGImageDestinationFinalize(png))
      return (image, Array(bytes as Data))
    }

    @available(iOS 16, macOS 13, *)
    private func expectMatchingPaint(
      _ apple: some View, _ remote: some RemoteView, expected: CGRect,
      blue: CGRect? = nil, fixture: String? = nil,
      sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
      let document = RemoteDocument(width: Double(documentWidth), height: Double(documentHeight)) {
        remote
      }
      let bytes = Data(try document.encode())
      let viewport = CGSize(width: documentWidth, height: documentHeight)
      let remoteImage = try await SwiftUIParityArtifacts.render(bytes, size: viewport)
      let remoteBounds = try paintedBounds(remoteImage, channel: 0)
      #expect(remoteBounds == expected, sourceLocation: sourceLocation)
      if let blue {
        #expect(try paintedBounds(remoteImage, channel: 2) == blue, sourceLocation: sourceLocation)
      }
      let renderer = ImageRenderer(
        content: apple.frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
      )
      renderer.scale = 1
      let appleImage = try #require(renderer.cgImage)
      let appleBounds = try paintedBounds(appleImage, channel: 0)
      #expect(appleBounds == expected, sourceLocation: sourceLocation)
      #expect(remoteBounds == appleBounds, sourceLocation: sourceLocation)
      if let blue {
        #expect(try paintedBounds(appleImage, channel: 2) == blue, sourceLocation: sourceLocation)
      }
      if let fixture {
        try SwiftUIParityArtifacts.record(
          fixture, document: bytes, reference: appleImage, rendered: remoteImage)
      }
    }

    private func paintedBounds(_ image: CGImage, channel: Int) throws -> CGRect {
      let stride = image.width * 4
      var bytes = [UInt8](repeating: 0, count: stride * image.height)
      try bytes.withUnsafeMutableBytes { storage in
        let context = try #require(
          CGContext(
            data: storage.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      var bounds = CGRect.null
      let dominantChannel: UInt8 = 150
      let secondaryChannelLimit: UInt8 = 100
      for y in 0..<image.height {
        for x in 0..<image.width {
          let pixel = y * stride + x * 4
          if bytes[pixel + channel] > dominantChannel && bytes[pixel + 1] < secondaryChannelLimit
            && bytes[pixel + 2 - channel] < secondaryChannelLimit
          {
            bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
          }
        }
      }
      return bounds
    }
  }
#endif
