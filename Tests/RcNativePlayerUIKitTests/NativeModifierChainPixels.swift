import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// A chain document painted at one pixel per point by the platform's own player.
@MainActor enum ModifierChainPixels {
  #if canImport(UIKit)
    /// `document` laid out in a frame of its size, right to left when `rightToLeft`, painted at
    /// one pixel per point.
    static func frame(_ document: ChainDocument, rightToLeft: Bool) throws -> CGImage {
      let snapshot = try NativeSwiftDocumentSession.open(data: document.wireBytes).snapshot()
      let images = snapshot.images.map {
        NativeImageResource(
          id: $0.id, width: $0.width, height: $0.height, type: $0.type, encoding: $0.encoding,
          data: $0.data)
      }
      let resources = try NativeResourceStore(
        resources: images, fonts: [], limits: .default,
        cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
      let view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: resources.images, fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      if rightToLeft { view.layoutDirection = .rightToLeft }
      view.frame = CGRect(x: 0, y: 0, width: document.width, height: document.height)
      view.layoutIfNeeded()
      // A view outside a window draws at the screen's scale; shrinking that drawing to one pixel
      // per point smears every edge by a fraction of a pixel, which the screen never does.
      drawAtOnePixelPerPoint(view)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        view.layer.render(in: context.cgContext)
      }
      return try #require(image.cgImage)
    }

    private static func drawAtOnePixelPerPoint(_ view: UIView) {
      view.contentScaleFactor = 1
      view.subviews.forEach(drawAtOnePixelPerPoint)
    }
  #elseif canImport(AppKit)
    /// `document` painted at one pixel per point in a frame of its size.
    static func frame(_ document: ChainDocument) throws -> CGImage {
      try ChainGoldenManifest.decodePNG(
        NativeAppKitWindowController.renderPNG(
          data: document.wireBytes, pixelWidth: document.width, pixelHeight: document.height,
          density: 1))
    }
  #endif
}

extension RGBAImage {
  /// The pixels a colour without red covers on a white page, an edge pixel counting by its share.
  var redlessCoverageOnWhite: Double {
    let fullChannel = Double(UInt8.max)
    return stride(from: 0, to: bytes.count, by: Self.bytesPerPixel).reduce(0) { sum, redOffset in
      sum + (fullChannel - Double(bytes[redOffset])) / fullChannel
    }
  }
}
