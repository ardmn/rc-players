import RcCreationSwiftUI
import Testing

@Suite struct SwiftUIDividerWireTests {
  @Test func aDividerAdoptsTheStackAxisThroughCustomViewsAndModifiers() throws {
    let automatic = RemoteDocument(width: 80, height: 60) {
      RemoteHStack(spacing: 0) {
        RemoteGroup {
          NestedDivider().padding(.horizontal, 2).frame(height: 26)
        }
      }
    }
    let explicit = RemoteDocument(width: 80, height: 60) {
      RemoteHStack(spacing: 0) {
        RemoteDivider(.vertical).padding(.horizontal, 2).frame(height: 26)
      }
    }
    #expect(try automatic.encode() == explicit.encode())
  }

  @Test func aRealZStackRestoresTheHorizontalDefault() throws {
    let automatic = RemoteDocument(width: 80, height: 60) {
      RemoteHStack(spacing: 0) {
        RemoteZStack { RemoteDivider() }
        RemoteVStack(spacing: 0) { RemoteDivider() }
      }
    }
    let explicit = RemoteDocument(width: 80, height: 60) {
      RemoteHStack(spacing: 0) {
        RemoteZStack { RemoteDivider(.horizontal) }
        RemoteVStack(spacing: 0) { RemoteDivider(.horizontal) }
      }
    }
    #expect(try automatic.encode() == explicit.encode())
  }

  @Test func scrollViewsPreserveTheNearestRealStackAxis() throws {
    func bareScroll(_ divider: RemoteDivider) -> RemoteDocument {
      RemoteDocument(width: 80, height: 60) {
        RemoteScrollView(.horizontal) {
          divider.frame(width: 40, height: 28)
        }
      }
    }

    func innerStack(_ divider: RemoteDivider) -> RemoteDocument {
      RemoteDocument(width: 80, height: 60) {
        RemoteScrollView(.horizontal) {
          RemoteHStack(spacing: 0) {
            divider.frame(width: 40, height: 28)
          }
        }
      }
    }

    func outerStack(_ axis: RemoteAxis, _ divider: RemoteDivider) -> RemoteDocument {
      RemoteDocument(width: 80, height: 60) {
        RemoteHStack(spacing: 0) {
          RemoteScrollView(axis) {
            divider.frame(width: 40, height: 28)
          }
        }
      }
    }

    #expect(
      try bareScroll(RemoteDivider()).encode() == bareScroll(RemoteDivider(.horizontal)).encode())
    #expect(
      try innerStack(RemoteDivider()).encode() == innerStack(RemoteDivider(.vertical)).encode())
    for axis in [RemoteAxis.horizontal, .vertical] {
      #expect(
        try outerStack(axis, RemoteDivider()).encode()
          == outerStack(axis, RemoteDivider(.vertical)).encode())
    }
  }

  private struct NestedDivider: RemoteView {
    var body: some RemoteView { RemoteDivider() }
  }
}

#if os(macOS) || os(iOS)
  import CoreGraphics
  import SwiftUI

  @MainActor @Suite struct SwiftUIDividerParityTests {
    @available(iOS 16, macOS 13, *)
    @Test func aDividerTraversesTheSameAxisAsSwiftUI() async throws {
      let canvas = CGSize(width: 80, height: 60)
      let reference = HStack(spacing: 0) { Divider().padding(.horizontal, 2) }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.colorScheme, .light)
        .background(.white)
      let document = RemoteDocument(width: canvas.width, height: canvas.height) {
        RemoteHStack(spacing: 0) { RemoteDivider().padding(.horizontal, 2) }
          .frame(width: canvas.width, height: canvas.height)
          .background(RemoteColor.white)
      }
      let renderer = ImageRenderer(content: reference)
      renderer.scale = 1
      let apple = try #require(renderer.cgImage)
      let bytes = try document.encodedData()
      let remote = try await SwiftUIParityArtifacts.render(bytes, size: canvas)

      for image in [apple, remote] {
        let bounds = try inkBounds(image)
        let center = CGRect(
          x: canvas.width / 2 - 1, y: 0, width: 2, height: canvas.height)
        #expect(bounds.height == canvas.height)
        #expect(!bounds.isEmpty && center.contains(bounds))
      }
    }

    private func inkBounds(_ image: CGImage) throws -> CGRect {
      let bytesPerPixel = 4
      let stride = image.width * bytesPerPixel
      var pixels = [UInt8](repeating: 0, count: stride * image.height)
      let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      try pixels.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: stride, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      var bounds = CGRect.null
      let almostWhite: UInt8 = 250
      for y in 0..<image.height {
        for x in 0..<image.width where pixels[y * stride + x * bytesPerPixel] < almostWhite {
          bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
      return bounds
    }
  }
#endif
