#if canImport(AppKit)
  import AppKit
  import CoreGraphics
  import Foundation
  import ImageIO
  import RcCreationSwiftUI
  import RcNativePlayerUIKit
  import RcWireOperations
  import SwiftUI
  import Testing

  @MainActor
  @Suite struct SwiftUIImageParityTests {
    private let imageWidth = 28
    private let imageHeight = 12
    private let documentWidth = 100
    private let documentHeight = 80

    @Test func imageKeepsIntrinsicSizeInLargerFrame() throws {
      let (bitmap, png) = try bitmap()
      let apple = Image(decorative: bitmap, scale: 1)
        .frame(width: 60, height: 40, alignment: .topLeading)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .frame(width: 60, height: 40, alignment: .topLeading)
      try expectMatchingPaint(apple, remote, expected: CGRect(x: 0, y: 0, width: 28, height: 12))
    }

    @Test func scalingWithoutResizableKeepsIntrinsicSize() throws {
      let (bitmap, png) = try bitmap()
      let apple = Image(decorative: bitmap, scale: 1)
        .scaledToFit()
        .frame(width: 56, height: 40, alignment: .topLeading)
      let remote = RemoteImage(png: png, pixelWidth: imageWidth, pixelHeight: imageHeight)
        .scaledToFit()
        .frame(width: 56, height: 40, alignment: .topLeading)
      try expectMatchingPaint(apple, remote, expected: CGRect(x: 0, y: 0, width: 28, height: 12))
    }

    @Test func resizableImageStretchesToItsFrame() throws {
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
      try expectMatchingPaint(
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

    @Test func resizableImagePaintFitsInACenteredFrame() throws {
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
      try expectMatchingPaint(
        apple,
        image.aspectRatio(contentMode: .fit)
          .frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight)), expected: expected)
      try expectMatchingPaint(
        apple, image.scaledToFit().frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight)),
        expected: expected)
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
      let data = try #require(
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
      return (image, Array(data))
    }

    private func expectMatchingPaint(
      _ apple: some View, _ remote: some RemoteView, expected: CGRect,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let document = RemoteDocument(width: Double(documentWidth), height: Double(documentHeight)) {
        remote
      }
      let png = try NativeAppKitWindowController.renderPNG(
        data: Data(document.encode()), pixelWidth: documentWidth, pixelHeight: documentHeight,
        density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      let remoteImage = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      let remoteBounds = try redBounds(remoteImage)
      #expect(remoteBounds == expected, sourceLocation: sourceLocation)
      if #available(macOS 13, *) {
        let renderer = ImageRenderer(
          content: apple.frame(
            width: CGFloat(documentWidth), height: CGFloat(documentHeight),
            alignment: .topLeading))
        renderer.scale = 1
        let appleImage = try #require(renderer.cgImage)
        let appleBounds = try redBounds(appleImage)
        #expect(appleBounds == expected, sourceLocation: sourceLocation)
        #expect(remoteBounds == appleBounds, sourceLocation: sourceLocation)
      }
    }

    private func redBounds(_ image: CGImage) throws -> CGRect {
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
      for y in 0..<image.height {
        for x in 0..<image.width {
          let pixel = y * stride + x * 4
          if bytes[pixel] > 150 && bytes[pixel + 1] < 100 && bytes[pixel + 2] < 100 {
            bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
          }
        }
      }
      return bounds
    }
  }
#endif
