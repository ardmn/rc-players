import CoreGraphics
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

@MainActor @Suite struct NativeClipPathRenderTests {
  private typealias Opcode = NativeSwiftWireOpcode
  private typealias Region = NativeSwiftClipRegionOp

  private enum PathGeometry {
    case missing
    case empty
    case nestedRectangles(NativeSwiftPathWinding)
  }

  private let width = 80
  private let height = 60
  private let pathID = 42
  private let pathWindingShift = 24
  private let clippedRect = CGRect(x: 40, y: 10, width: 7, height: 5)
  private let restoredRect = CGRect(x: 4, y: 2, width: 7, height: 5)
  private let holeRect = CGRect(x: 42, y: 11, width: 3, height: 3)
  private let redARGB = 0xffff_0000
  private let blueARGB = 0xff00_00ff
  private let dominantColorThreshold: UInt8 = 150
  private let secondaryColorThreshold: UInt8 = 100

  @Test(arguments: [Region.intersect, Region.replace])
  func emptyPathClipsEverythingUntilRestore(region: Int) throws {
    let pixels = try measurePixels(in: document(path: .empty, region: region))
    #expect(pixels.red == 0)
    #expect(pixels.restoredDrawingIsVisible)
  }

  @Test func subtractingAnEmptyPathLeavesTheClipIntact() throws {
    let pixels = try measurePixels(in: document(path: .empty, region: Region.difference))
    #expect(pixels.red == Int(clippedRect.width * clippedRect.height))
    #expect(pixels.restoredDrawingIsVisible)
  }

  @Test(arguments: [NativeSwiftPathWinding.nonZero, .evenOdd])
  func nonemptyIntersectionUsesTheDeclaredWinding(winding: NativeSwiftPathWinding) throws {
    let pixels = try measurePixels(
      in: document(path: .nestedRectangles(winding), region: Region.intersect))
    let pathArea = clippedRect.width * clippedRect.height
    let holeArea = winding == .evenOdd ? holeRect.width * holeRect.height : 0
    #expect(pixels.red == Int(pathArea - holeArea))
    #expect(pixels.restoredDrawingIsVisible)
  }

  @Test func aMissingClipPathIsMalformed() throws {
    let missingPathDocument = document(path: .missing, region: Region.intersect)
    do {
      _ = try NativeSwiftDocumentSession.open(data: missingPathDocument)
      Issue.record("A clip referring to an undeclared path was accepted.")
    } catch NativeSwiftCoreError.malformed(_, let reason) {
      #expect(reason == "Missing path \(pathID)")
    }
  }

  private func document(path: PathGeometry, region: Int) -> Data {
    let wire = NativeTestWire()
    wire.header(width: width, height: height)
    switch path {
    case .missing:
      break
    case .empty:
      wire.u8(Opcode.dataPath).int(pathID).int(1)
        .int(NativeTestWire.reference(NativeSwiftPathCommand.done))
    case .nestedRectangles(let winding):
      func contour(_ rectangle: CGRect) -> [Int] {
        func point(_ x: CGFloat, _ y: CGFloat) -> [Int] {
          [Int(Float(x).bitPattern), Int(Float(y).bitPattern)]
        }
        func tag(_ command: Int) -> [Int] { [NativeTestWire.reference(command)] }
        let move = tag(NativeSwiftPathCommand.move)
        let line = tag(NativeSwiftPathCommand.line)
        let close = tag(NativeSwiftPathCommand.close)
        let topLeft = point(rectangle.minX, rectangle.minY)
        let topRight = point(rectangle.maxX, rectangle.minY)
        let bottomRight = point(rectangle.maxX, rectangle.maxY)
        let bottomLeft = point(rectangle.minX, rectangle.maxY)
        return move + topLeft
          + line + topLeft + topRight
          + line + topRight + bottomRight
          + line + bottomRight + bottomLeft + close
      }
      let words =
        contour(clippedRect) + contour(holeRect)
        + [NativeTestWire.reference(NativeSwiftPathCommand.done)]
      wire.u8(Opcode.dataPath).int(pathID | winding.rawValue << pathWindingShift).int(words.count)
      for pathWord in words { wire.int(pathWord) }
    }
    func drawRect(_ rectangle: CGRect, argb: Int) {
      wire.u8(Opcode.paintValues).int(2).int(NativeSwiftPaintCommand.color).int(argb)
      wire.u8(Opcode.drawRect).float(Float(rectangle.minX)).float(Float(rectangle.minY))
        .float(Float(rectangle.maxX)).float(Float(rectangle.maxY))
    }
    wire.u8(Opcode.layoutRoot).int(1).u8(Opcode.layoutCanvas).int(2).int(-1)
    wire.u8(Opcode.modifierWidth).int(NativeSwiftDimensionType.exact).float(Float(width))
    wire.u8(Opcode.modifierHeight).int(NativeSwiftDimensionType.exact).float(Float(height))
    wire.u8(Opcode.layoutContent).int(3).u8(Opcode.layoutCanvasContent).int(4)
    wire.u8(Opcode.matrixSave).u8(Opcode.clipPath)
      .int(region << NativeSwiftClipPathOperand.regionOpShift | pathID)
    drawRect(clippedRect, argb: redARGB)
    wire.u8(Opcode.matrixRestore)
    drawRect(restoredRect, argb: blueARGB)
    for _ in 0..<4 { wire.u8(Opcode.containerEnd) }
    return wire.data
  }

  private func measurePixels(in document: Data) throws
    -> (red: Int, restoredDrawingIsVisible: Bool)
  {
    let image = try frame(document)
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
    try pixels.withUnsafeMutableBytes { bytes in
      let context = try #require(
        CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    var red = 0
    for offset in stride(from: 0, to: pixels.count, by: 4) {
      if pixels[offset] > dominantColorThreshold, pixels[offset + 1] < secondaryColorThreshold,
        pixels[offset + 2] < secondaryColorThreshold
      {
        red += 1
      }
    }
    // Sample the interior of the blue rectangle to verify that restore permits later drawing.
    let restoredInterior = restoredRect.insetBy(dx: 1, dy: 1)
    let restoredDrawingIsVisible = (Int(restoredInterior.minY)..<Int(restoredInterior.maxY))
      .allSatisfy { y in
        (Int(restoredInterior.minX)..<Int(restoredInterior.maxX)).allSatisfy { x in
          let offset = y * bytesPerRow + x * 4
          return pixels[offset + 2] > dominantColorThreshold
            && pixels[offset + 1] < secondaryColorThreshold
            && pixels[offset] < secondaryColorThreshold
        }
      }
    return (red, restoredDrawingIsVisible)
  }

  #if canImport(UIKit)
    private func frame(_ document: Data) throws -> CGImage {
      let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()
      let view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(x: 0, y: 0, width: width, height: height)
      view.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let frame = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        view.layer.render(in: context.cgContext)
      }
      return try #require(frame.cgImage)
    }
  #elseif canImport(AppKit)
    private func frame(_ document: Data) throws -> CGImage {
      let png = try NativeAppKitWindowController.renderPNG(
        data: document, pixelWidth: width, pixelHeight: height, density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
  #endif
}
