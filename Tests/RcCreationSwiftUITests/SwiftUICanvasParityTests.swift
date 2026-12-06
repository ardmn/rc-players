import Foundation
import RcCreationSwiftUI
import RcWireOperations
import Testing

@Suite struct SwiftUICanvasWireTests {
  @Test func canvasTransformsPreserveUnitsAndDrawingOrder() throws {
    let displayScale = 2.0
    let offset = CGPoint(x: 12, y: 7)
    let scale = CGSize(width: 2, height: 3)
    let rect = RemoteRect(x: 4, y: 2, width: 7, height: 5)
    let document = RemoteDocument(width: 80, height: 60, displayScale: displayScale) {
      RemoteCanvas { context, _ in
        var transformed = context
        transformed.translateBy(x: offset.x, y: offset.y)
        transformed.fill(.rect(rect), with: .red)
        transformed.scaleBy(x: scale.width, y: scale.height)
        transformed.fill(.rect(rect), with: .red)
        context.fill(.rect(rect), with: .blue)
      }
    }

    let wire = try WireDocument.load(from: document.encode())
    let operations = wire.operations.filter {
      switch $0 {
      case .matrixSave, .matrixRestore, .matrixTranslate, .matrixScale, .drawRect: true
      default: false
      }
    }
    let drawRect = WireOperation.drawRect(
      DrawRect(left: 8, top: 4, right: 22, bottom: 14))
    #expect(
      operations == [
        .matrixSave(MatrixSave()),
        .matrixTranslate(
          MatrixTranslate(
            dx: Float(Double(offset.x) * displayScale), dy: Float(Double(offset.y) * displayScale))),
        drawRect,
        .matrixScale(MatrixScale(scaleX: Float(scale.width), scaleY: Float(scale.height))),
        drawRect,
        .matrixRestore(MatrixRestore()),
        drawRect,
      ])
  }
}

#if canImport(AppKit)
  import AppKit
  import CoreGraphics
  import ImageIO
  import RcNativePlayerUIKit
  import SwiftUI

  @MainActor
  @Suite struct SwiftUICanvasParityTests {
    private let size = CGSize(width: 80, height: 60)
    private let mark = CGRect(x: 4, y: 2, width: 7, height: 5)
    private let red = Color(red: 1, green: 0, blue: 0)
    private let blue = Color(red: 0, green: 0, blue: 1)

    @available(macOS 13, *)
    @Test func copiedCanvasContextTransformsOnlyItsDraws() throws {
      let offset = CGPoint(x: 20, y: 9)
      let scale = CGSize(width: 2, height: 3)
      let rect = remoteMark
      let remoteRed = RemoteColor(red: 1, green: 0, blue: 0)
      let remoteBlue = RemoteColor(red: 0, green: 0, blue: 1)
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteCanvas { context, _ in
          var transformed = context
          transformed.translateBy(x: offset.x, y: offset.y)
          transformed.scaleBy(x: scale.width, y: scale.height)
          transformed.fill(.rect(rect), with: remoteRed)
          context.fill(.rect(rect), with: remoteBlue)
        }
        .frame(width: size.width, height: size.height)
      }
      let reference = Canvas { context, _ in
        var transformed = context
        transformed.translateBy(x: offset.x, y: offset.y)
        transformed.scaleBy(x: scale.width, y: scale.height)
        transformed.fill(Path(mark), with: .color(red))
        context.fill(Path(mark), with: .color(blue))
      }
      .frame(width: size.width, height: size.height)

      let bounds = try matchingBounds(document, reference)
      #expect(
        bounds.red
          == mark.applying(
            CGAffineTransform(translationX: offset.x, y: offset.y).scaledBy(
              x: scale.width, y: scale.height)))
      #expect(bounds.blue == mark)
    }

    @available(macOS 13, *)
    @Test func canvasTranslationReadsEachCanvasLiveSize() throws {
      let rect = remoteMark
      let canvas = RemoteCanvas { context, size in
        context.translateBy(x: size.center.x, y: size.center.y)
        context.fill(.rect(rect), with: .red)
      }
      for canvasSize in [CGSize(width: 40, height: 24), size] {
        let document = RemoteDocument(width: size.width, height: size.height) {
          canvas
            .frame(width: canvasSize.width, height: canvasSize.height)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        let reference = Canvas { context, size in
          context.translateBy(x: size.width / 2, y: size.height / 2)
          context.fill(Path(mark), with: .color(red))
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .frame(width: size.width, height: size.height, alignment: .topLeading)

        let bounds = try matchingBounds(document, reference)
        #expect(bounds.red == mark.offsetBy(dx: canvasSize.width / 2, dy: canvasSize.height / 2))
      }
    }

    private var remoteMark: RemoteRect {
      RemoteRect(
        x: RemoteFloat(Double(mark.origin.x)), y: RemoteFloat(Double(mark.origin.y)),
        width: RemoteFloat(Double(mark.width)), height: RemoteFloat(Double(mark.height)))
    }

    @available(macOS 13, *)
    private func matchingBounds(_ document: RemoteDocument, _ reference: some View) throws
      -> (red: CGRect, blue: CGRect)
    {
      let renderer = ImageRenderer(content: reference.environment(\.layoutDirection, .leftToRight))
      renderer.scale = 1
      let expected = try #require(renderer.cgImage)
      let png = try NativeAppKitWindowController.renderPNG(
        data: Data(document.encode()), pixelWidth: Int(document.width),
        pixelHeight: Int(document.height), density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      let actual = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      let expectedBounds = try colorBounds(expected)
      let actualBounds = try colorBounds(actual)
      #expect(actualBounds.red == expectedBounds.red)
      #expect(actualBounds.blue == expectedBounds.blue)
      return actualBounds
    }

    private func colorBounds(_ image: CGImage) throws -> (red: CGRect, blue: CGRect) {
      let channels = 4
      let stride = image.width * channels
      let bitsPerComponent = 8
      var bytes = [UInt8](repeating: 0, count: stride * image.height)
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: bitsPerComponent, bytesPerRow: stride,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      let dominant: UInt8 = 150
      let other: UInt8 = 100
      var red = CGRect.null
      var blue = CGRect.null
      for y in 0..<image.height {
        for x in 0..<image.width {
          let index = y * stride + x * channels
          let pixel = CGRect(x: x, y: y, width: 1, height: 1)
          if bytes[index] > dominant, bytes[index + 1] < other, bytes[index + 2] < other {
            red = red.union(pixel)
          }
          if bytes[index + 2] > dominant, bytes[index + 1] < other, bytes[index] < other {
            blue = blue.union(pixel)
          }
        }
      }
      return (red, blue)
    }
  }
#endif
