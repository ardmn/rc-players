#if canImport(AppKit)
  import AppKit
  import CoreGraphics
  import Foundation
  import ImageIO
  import RcCreationSwiftUI
  import RcNativePlayerUIKit
  import SwiftUI
  import Testing

  @MainActor
  @Suite struct SwiftUILayoutRenderingTests {
    private let childWidth = 30
    private let childHeight = 12
    private let referenceRed = Color(red: 1, green: 0, blue: 0)

    @Test func canvasShapesUseTheirMeasuredFrameOnTheFirstDraw() throws {
      let document = RemoteDocument(width: 100, height: 100) {
        RemoteRectangle().fill(.red).frame(width: 20, height: 30)
      }
      #expect(try redBounds(document) == CGRect(x: 0, y: 0, width: 20, height: 30))
    }

    @Test func repeatedOffsetsMoveWithoutResizingTheContent() throws {
      let document = RemoteDocument(width: 100, height: 100) {
        RemoteColor.red.frame(width: 20, height: 30)
          .offset(x: 10, y: 5)
          .offset(CGSize(width: 15, height: 7))
      }
      #expect(try redBounds(document) == CGRect(x: 25, y: 12, width: 20, height: 30))
    }

    @Test func hiddenContentKeepsItsSpaceBetweenVisibleSiblings() throws {
      let width: CGFloat = 12
      let height: CGFloat = 10
      let spacing: CGFloat = 3
      let documentWidth = 3 * width + 2 * spacing
      let reference = HStack(spacing: spacing) {
        referenceRed.frame(width: width, height: height)
        Color.blue.frame(width: width, height: height).hidden()
        referenceRed.frame(width: width, height: height)
      }
      let document = RemoteDocument(width: Double(documentWidth), height: Double(height)) {
        RemoteHStack(spacing: spacing) {
          RemoteColor.red.frame(width: width, height: height)
          RemoteColor.blue.frame(width: width, height: height).hidden()
          RemoteColor.red.frame(width: width, height: height)
        }
      }
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(x: 0, y: 0, width: documentWidth, height: height))
      let rendered = try pixels(document)
      let rowStart = Int(height / 2) * Int(documentWidth) * 4
      let rowAlpha = (0..<Int(documentWidth)).map { rendered[rowStart + $0 * 4 + 3] }
      let painted = Array(repeating: UInt8.max, count: Int(width))
      let gap = Array(repeating: UInt8.zero, count: Int(width + 2 * spacing))
      #expect(rowAlpha == painted + gap + painted)
    }

    @Test func flexibleRowSharesTheSpaceLeftAfterItsGap() throws {
      let dimension = 50
      let gap = 4
      let share = (dimension - gap) / 2
      let document = RemoteDocument(width: Double(dimension), height: Double(dimension)) {
        RemoteHStack(spacing: CGFloat(gap)) {
          RemoteColor.red
          RemoteColor.blue
        }
        .frame(width: CGFloat(dimension), height: CGFloat(dimension))
      }
      let reference = HStack(spacing: CGFloat(gap)) {
        referenceRed
        Color.blue
      }
      .frame(width: CGFloat(dimension), height: CGFloat(dimension))
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(x: 0, y: 0, width: share, height: dimension))
      let rendered = try pixels(document)
      let separator = ((dimension / 2) * dimension + share + gap / 2) * 4
      let nextColor = ((dimension / 2) * dimension + share + gap) * 4
      #expect(rendered[separator + 3] == 0)
      #expect(rendered[nextColor + 2] > rendered[nextColor])
    }

    @Test func paddingKeepsAFillFlexibleInARow() throws {
      let dimension = 50
      let gap = 4
      let inset = 2
      let share = (dimension - gap) / 2
      let document = RemoteDocument(width: Double(dimension), height: Double(dimension)) {
        RemoteHStack(spacing: CGFloat(gap)) {
          RemoteColor.red.padding(CGFloat(inset))
          RemoteColor.blue
        }
        .frame(width: CGFloat(dimension), height: CGFloat(dimension))
      }
      #expect(
        try redBounds(document)
          == CGRect(x: inset, y: inset, width: share - 2 * inset, height: dimension - 2 * inset))
    }

    @Test func flexibleColumnSharesTheSpaceLeftAfterItsGap() throws {
      let dimension = 50
      let gap = 4
      let document = RemoteDocument(width: Double(dimension), height: Double(dimension)) {
        RemoteVStack(spacing: CGFloat(gap)) {
          RemoteColor.red
          RemoteColor.blue
        }
        .frame(width: CGFloat(dimension), height: CGFloat(dimension))
      }
      let reference = VStack(spacing: CGFloat(gap)) {
        referenceRed
        Color.blue
      }
      .frame(width: CGFloat(dimension), height: CGFloat(dimension))
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(x: 0, y: 0, width: dimension, height: (dimension - gap) / 2))
    }

    @available(macOS 13, *)
    @Test func fixedSpacerNodesCanRepresentUnequalAppleStackGaps() throws {
      let side = 10
      let fixedSpacerHeight = 4
      let implicitColorGap = ImageRenderer(
        content: VStack {
          Color.clear.frame(width: CGFloat(side), height: CGFloat(side))
          Color.clear.frame(width: CGFloat(side), height: CGFloat(side))
        })
      implicitColorGap.scale = 1
      let pair = try #require(implicitColorGap.cgImage)
      let colorGap = pair.height - 2 * side
      try #require(colorGap > 0)

      // SwiftUI leaves no gap beside Spacer and gives the last pair its color-to-color gap.
      let reference = VStack {
        Color.clear.frame(width: CGFloat(side), height: CGFloat(side))
        Spacer().frame(height: CGFloat(fixedSpacerHeight))
        referenceRed.frame(width: CGFloat(side), height: CGFloat(side))
        Color.blue.frame(width: CGFloat(side), height: CGFloat(side))
      }
      let document = RemoteDocument(
        width: Double(side), height: Double(3 * side + fixedSpacerHeight + colorGap)
      ) {
        RemoteVStack(spacing: 0) {
          RemoteColor.clear.frame(width: CGFloat(side), height: CGFloat(side))
          RemoteSpacer(length: RemoteFloat(fixedSpacerHeight))
          RemoteColor.red.frame(width: CGFloat(side), height: CGFloat(side))
          RemoteSpacer(length: RemoteFloat(colorGap))
          RemoteColor.blue.frame(width: CGFloat(side), height: CGFloat(side))
        }
      }
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(x: 0, y: side + fixedSpacerHeight, width: side, height: side))
      let rendered = try pixels(document)
      let channels = 4
      let gapStart = (2 * side + fixedSpacerHeight) * side * channels
      let blueStart = gapStart + colorGap * side * channels
      #expect(rendered[gapStart + 3] == 0)
      #expect(rendered[blueStart + 2] > rendered[blueStart])
    }

    @Test func aDecoratedSpacerLeavesRoomForFixedSiblings() throws {
      let rowWidth = 100
      let fixedWidth = 20
      let document = RemoteDocument(width: Double(rowWidth), height: Double(fixedWidth)) {
        RemoteHStack(spacing: 0) {
          RemoteColor.blue.frame(width: CGFloat(fixedWidth), height: CGFloat(fixedWidth))
          RemoteSpacer().background(.green).clipped()
          RemoteColor.red.frame(width: CGFloat(fixedWidth), height: CGFloat(fixedWidth))
        }
        .frame(width: CGFloat(rowWidth), height: CGFloat(fixedWidth))
      }
      #expect(
        try redBounds(document)
          == CGRect(x: rowWidth - fixedWidth, y: 0, width: fixedWidth, height: fixedWidth))
    }

    @Test func aWeightedRowReservesBothSpacingAndChildPadding() throws {
      let rowWidth = 100
      let fixedWidth = 20
      let gap = 10
      let childPadding = 5
      let document = RemoteDocument(width: Double(rowWidth), height: Double(fixedWidth)) {
        RemoteHStack(spacing: CGFloat(gap)) {
          RemoteColor.blue.frame(width: CGFloat(fixedWidth), height: CGFloat(fixedWidth))
          RemoteColor.red.frame(width: CGFloat(fixedWidth), height: CGFloat(fixedWidth))
            .padding(.leading, RemoteFloat(Double(childPadding)))
          RemoteSpacer()
        }
        .frame(width: CGFloat(rowWidth), height: CGFloat(fixedWidth))
      }
      #expect(
        try redBounds(document)
          == CGRect(x: fixedWidth + gap + childPadding, y: 0, width: fixedWidth, height: fixedWidth)
      )
    }

    @Test func fixedFramePlacesItsChildAtBottomTrailing() throws {
      let frameWidth = 100
      let frameHeight = 40
      let document = RemoteDocument(width: Double(frameWidth), height: Double(frameHeight)) {
        RemoteColor.red
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .frame(
            width: CGFloat(frameWidth), height: CGFloat(frameHeight), alignment: .bottomTrailing)
      }
      let reference =
        referenceRed
        .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
        .frame(width: CGFloat(frameWidth), height: CGFloat(frameHeight), alignment: .bottomTrailing)
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(
          x: frameWidth - childWidth, y: frameHeight - childHeight,
          width: childWidth, height: childHeight))
    }

    @Test func repeatedPaddingAddsBothInsets() throws {
      let firstInset = 8
      let secondInset = 12
      let inset = firstInset + secondInset
      let document = RemoteDocument(
        width: Double(childWidth + 2 * inset), height: Double(childHeight + 2 * inset)
      ) {
        RemoteColor.red
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .padding(CGFloat(firstInset))
          .padding(CGFloat(secondInset))
      }
      #expect(
        try redBounds(document)
          == CGRect(x: inset, y: inset, width: childWidth, height: childHeight))
    }

    @Test func backgroundCoversOnlyTheSpaceInsideItsModifier() throws {
      let inset = 8
      let width = childWidth + 2 * inset
      let height = childHeight + 2 * inset
      let covering = RemoteDocument(width: Double(width), height: Double(height)) {
        RemoteColor.clear
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .padding(CGFloat(inset))
          .background(.red)
      }
      let insetBackground = RemoteDocument(width: Double(width), height: Double(height)) {
        RemoteColor.clear
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .background(.red)
          .padding(CGFloat(inset))
      }
      let reference = Color.clear.frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
      try expectMatchingRedBounds(
        covering, reference: reference.padding(CGFloat(inset)).background(referenceRed),
        expected: CGRect(x: 0, y: 0, width: width, height: height))
      try expectMatchingRedBounds(
        insetBackground, reference: reference.background(referenceRed).padding(CGFloat(inset)),
        expected: CGRect(x: inset, y: inset, width: childWidth, height: childHeight))
    }

    @Test func edgePaddingAccumulatesAcrossBothAxes() throws {
      let horizontal = 12
      let vertical = 6
      let document = RemoteDocument(
        width: Double(childWidth + 2 * horizontal), height: Double(childHeight + 2 * vertical)
      ) {
        RemoteColor.red
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .padding(.horizontal, RemoteFloat(Double(horizontal)))
          .padding(.vertical, RemoteFloat(Double(vertical)))
      }
      #expect(
        try redBounds(document)
          == CGRect(x: horizontal, y: vertical, width: childWidth, height: childHeight))
    }

    @Test func stackedOpacityCompositesAnEntireView() throws {
      let width = childWidth
      let height = childHeight
      let document = RemoteDocument(width: Double(width), height: Double(height)) {
        RemoteRectangle().fill(.red).opacity(0.5).opacity(0.5)
      }
      let rendered = try pixels(document)
      let centerAlpha = rendered[((height / 2) * width + width / 2) * 4 + 3]
      let quarterOpacity = 0.25
      #expect(abs(Double(centerAlpha) / 255 - quarterOpacity) < 0.02)
    }

    @Test func clippingMasksContentMovedOutsideTheFrame() throws {
      let displacement = 20
      let document = RemoteDocument(
        width: Double(childWidth + displacement), height: Double(childHeight)
      ) {
        RemoteColor.red
          .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
          .offset(CGSize(width: displacement, height: 0))
          .clipShape(RemoteRectangle())
      }
      let reference =
        referenceRed
        .frame(width: CGFloat(childWidth), height: CGFloat(childHeight))
        .offset(CGSize(width: displacement, height: 0))
        .clipShape(Rectangle())
        .frame(
          width: CGFloat(document.width), height: CGFloat(document.height), alignment: .topLeading)
      try expectMatchingRedBounds(
        document, reference: reference,
        expected: CGRect(
          x: displacement, y: 0, width: childWidth - displacement, height: childHeight))
    }

    @Test func onlyClippingBlocksAnOffsetButtonOutsideItsWrapper() throws {
      func isClickable(clipped: Bool) throws -> Bool {
        let document = RemoteDocument(width: 60, height: 40) {
          let button = RemoteColor.red.frame(width: 20, height: 20)
            .onTapGesture(.host("hit")).offset(CGSize(width: 10, height: 0)).opacity(1)
          if clipped {
            button.clipped()
          } else {
            button
          }
        }
        return try hasInteractiveContent(in: document, at: NSPoint(x: 25, y: 10))
      }

      #expect(try isClickable(clipped: false))
      #expect(try !isClickable(clipped: true))
    }

    @Test func hiddenContentDoesNotReceiveATap() throws {
      let dimension: CGFloat = 20
      func document(hidesContent: Bool) -> RemoteDocument {
        RemoteDocument(width: Double(dimension), height: Double(dimension)) {
          let target = RemoteColor.red.frame(width: dimension, height: dimension)
            .onTapGesture(.host("hit"))
          if hidesContent { target.hidden() } else { target }
        }
      }
      let center = NSPoint(x: dimension / 2, y: dimension / 2)
      #expect(try hasInteractiveContent(in: document(hidesContent: false), at: center))
      #expect(try !hasInteractiveContent(in: document(hidesContent: true), at: center))
    }

    private func hasInteractiveContent(in document: RemoteDocument, at point: NSPoint) throws
      -> Bool
    {
      let view = try NativeAppKitWindowController.makeView(data: Data(document.encode()))
      let bounds = NSRect(x: 0, y: 0, width: document.width, height: document.height)
      let window = NSWindow(
        contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer {
        window.contentView = nil
        window.close()
      }
      window.contentView = view
      view.frame = bounds
      view.layoutSubtreeIfNeeded()
      guard let target = view.hitTest(view.convert(point, to: view.superview)) else { return false }
      return target !== view
    }

    private func expectMatchingRedBounds(
      _ document: RemoteDocument, reference: some View, expected: CGRect,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let remote = try renderedImage(document)
      let remoteBounds = try redBounds(
        in: pixels(remote.image), width: remote.image.width, height: remote.image.height)
      #expect(remoteBounds == expected, sourceLocation: sourceLocation)
      if #available(macOS 13, *) {
        let renderer = ImageRenderer(
          content: reference.environment(\.layoutDirection, .leftToRight))
        renderer.scale = 1
        let image = try #require(renderer.cgImage, sourceLocation: sourceLocation)
        #expect(image.width == Int(document.width), sourceLocation: sourceLocation)
        #expect(image.height == Int(document.height), sourceLocation: sourceLocation)
        let referenceBounds = try redBounds(
          in: pixels(image), width: image.width, height: image.height)
        #expect(remoteBounds == referenceBounds, sourceLocation: sourceLocation)
        #if compiler(>=6.2)
          if remoteBounds != expected || remoteBounds != referenceBounds
            || image.width != remote.image.width || image.height != remote.image.height
          {
            Attachment.record(
              remote.png, named: "RemoteCompose.png", sourceLocation: sourceLocation)
            if let png = NSBitmapImageRep(cgImage: image).representation(
              using: .png, properties: [:])
            {
              Attachment.record(png, named: "AppleSwiftUI.png", sourceLocation: sourceLocation)
            }
          }
        #endif
      }
    }

    private func redBounds(_ document: RemoteDocument) throws -> CGRect {
      redBounds(in: try pixels(document), width: Int(document.width), height: Int(document.height))
    }

    /// Reads the inclusive painted bounds of red pixels in top-left image coordinates.
    private func redBounds(in bytes: [UInt8], width: Int, height: Int) -> CGRect {
      let channels = 4
      let stride = width * channels
      let minimumRed: UInt8 = 150
      let maximumOtherChannel: UInt8 = 100
      var bounds = CGRect.null
      for y in 0..<height {
        for x in 0..<width {
          let index = y * stride + x * channels
          if bytes[index] > minimumRed && bytes[index + 1] < maximumOtherChannel
            && bytes[index + 2] < maximumOtherChannel
          {
            bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
          }
        }
      }
      return bounds
    }
    private func pixels(_ document: RemoteDocument) throws -> [UInt8] {
      try pixels(renderedImage(document).image)
    }

    private func renderedImage(_ document: RemoteDocument) throws -> (png: Data, image: CGImage) {
      let width = Int(document.width)
      let height = Int(document.height)
      let png = try NativeAppKitWindowController.renderPNG(
        data: Data(document.encode()), pixelWidth: width, pixelHeight: height, density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      try #require(image.width == width && image.height == height)
      return (png, image)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
      let width = image.width
      let height = image.height
      let channels = 4
      let stride = width * channels
      let bitDepth = 8
      var bytes = [UInt8](repeating: 0, count: stride * height)
      try bytes.withUnsafeMutableBytes { storage in
        let context = try #require(
          CGContext(
            data: storage.baseAddress, width: width, height: height, bitsPerComponent: bitDepth,
            bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }

      return bytes
    }

  }
#endif
