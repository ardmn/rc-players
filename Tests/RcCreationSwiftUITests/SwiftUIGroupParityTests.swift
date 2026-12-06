import Foundation
import RcCreationSwiftUI
import Testing

@Suite struct SwiftUIGroupWireTests {
  @Test func groupModifiersEmitTheSameWireAsIndividualModifiers() throws {
    let red = RemoteColor(red: 1, green: 0, blue: 0)
    let blue = RemoteColor(red: 0, green: 0, blue: 1)
    let grouped = RemoteDocument(width: 60, height: 24) {
      RemoteHStack(spacing: 2) {
        RemoteGroup {
          RemoteColor.clear.frame(width: 6, height: 8).background(red)
          RemoteGroup {
            RemoteEmptyView()
            RemoteColor.clear.frame(width: 8, height: 6).background(blue)
          }
        }
        .padding(.horizontal, 2)
        .foregroundStyle(RemoteColor.white)
        .frame(width: 14, height: 14)
        RemoteColor.clear.frame(width: 8, height: 8).background(red)
      }
    }
    let expanded = RemoteDocument(width: 60, height: 24) {
      RemoteHStack(spacing: 2) {
        RemoteColor.clear.frame(width: 6, height: 8).background(red)
          .padding(.horizontal, 2).foregroundStyle(RemoteColor.white).frame(width: 14, height: 14)
        RemoteColor.clear.frame(width: 8, height: 6).background(blue)
          .padding(.horizontal, 2).foregroundStyle(RemoteColor.white).frame(width: 14, height: 14)
        RemoteColor.clear.frame(width: 8, height: 8).background(red)
      }
    }
    #expect(try grouped.encode() == expanded.encode())
  }

  private struct ColorPair: RemoteView {
    var body: some RemoteView {
      RemoteGroup {
        RemoteColor.red.frame(width: 6, height: 6)
        RemoteColor.blue.frame(width: 6, height: 6)
      }
    }
  }

  enum GroupPresentation: CaseIterable {
    case body, erased, availability
  }

  @RemoteViewBuilder
  private func pair(presentation: GroupPresentation) -> some RemoteView {
    switch presentation {
    case .body:
      ColorPair()
    case .erased:
      AnyRemoteView(ColorPair().body)
    case .availability:
      RemoteGroup {
        if #available(iOS 26, macOS 26, *) {  // lint-ok: availability erasure
          RemoteColor.red.frame(width: 6, height: 6)
          RemoteColor.blue.frame(width: 6, height: 6)
        } else {
          ColorPair()
        }
      }
    }
  }

  @Test(arguments: GroupPresentation.allCases)
  func groupThroughAViewBodyOrErasureKeepsItsMembers(presentation: GroupPresentation) throws {
    let grouped = RemoteDocument(width: 48, height: 24) {
      RemoteHStack(spacing: 2) {
        pair(presentation: presentation).frame(width: 14, height: 14)
      }
    }
    let expanded = RemoteDocument(width: 48, height: 24) {
      RemoteHStack(spacing: 2) {
        RemoteColor.red.frame(width: 6, height: 6).frame(width: 14, height: 14)
        RemoteColor.blue.frame(width: 6, height: 6).frame(width: 14, height: 14)
      }
    }
    #expect(try grouped.encode() == expanded.encode())
  }

  @Test func aGroupKeepsWeightedChildrenAndTheirGaps() throws {
    let grouped = RemoteDocument(width: 60, height: 24) {
      RemoteHStack(spacing: 4) {
        RemoteGroup {
          RemoteColor.red.frame(width: 12, height: 12)
          RemoteSpacer()
        }
        RemoteColor.blue.frame(width: 12, height: 12)
      }
      .frame(width: 60, height: 24)
    }
    let expanded = RemoteDocument(width: 60, height: 24) {
      RemoteHStack(spacing: 4) {
        RemoteColor.red.frame(width: 12, height: 12)
        RemoteSpacer()
        RemoteColor.blue.frame(width: 12, height: 12)
      }
      .frame(width: 60, height: 24)
    }
    #expect(try grouped.encode() == expanded.encode())
  }
}

#if canImport(AppKit) || os(iOS)
  import CoreGraphics
  import SwiftUI

  @MainActor @Suite struct SwiftUIGroupParityTests {
    @available(iOS 16, macOS 13, *)
    @Test func aGroupAppliesEachLayoutModifierToEveryMember() async throws {
      let size = CGSize(width: 60, height: 24)
      let red = Color(red: 1, green: 0, blue: 0)
      let blue = Color(red: 0, green: 0, blue: 1)
      let reference = HStack(spacing: 2) {
        Group {
          Color.clear.frame(width: 6, height: 8).background(red)
          Group {
            EmptyView()
            Color.clear.frame(width: 8, height: 6).background(blue)
          }
        }
        .padding(.horizontal, 2)
        .frame(width: 14, height: 14)
        Color.clear.frame(width: 8, height: 8).background(red)
      }
      .frame(width: size.width, height: size.height, alignment: .leading)
      .background(.black)
      let document = RemoteDocument(width: size.width, height: size.height) {
        RemoteHStack(spacing: 2) {
          RemoteGroup {
            RemoteColor.clear.frame(width: 6, height: 8)
              .background(RemoteColor(red: 1, green: 0, blue: 0))
            RemoteGroup {
              RemoteEmptyView()
              RemoteColor.clear.frame(width: 8, height: 6)
                .background(RemoteColor(red: 0, green: 0, blue: 1))
            }
          }
          .padding(.horizontal, 2)
          .frame(width: 14, height: 14)
          RemoteColor.clear.frame(width: 8, height: 8)
            .background(RemoteColor(red: 1, green: 0, blue: 0))
        }
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(RemoteColor.black)
      }
      let renderer = ImageRenderer(content: reference)
      renderer.scale = 1
      let apple = try #require(renderer.cgImage)
      let bytes = try document.encodedData()
      let remote = try await SwiftUIParityArtifacts.render(bytes, size: size)
      try SwiftUIParityArtifacts.record(
        "group-modifiers", document: bytes, reference: apple, rendered: remote)
      #expect(try bitmap(apple) == bitmap(remote))
    }

    private func bitmap(_ image: CGImage) throws -> [UInt8] {
      let stride = image.width * 4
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
      return pixels
    }
  }
#endif
