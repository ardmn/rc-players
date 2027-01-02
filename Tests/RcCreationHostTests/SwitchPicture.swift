#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import RcCreationFoundation
  import RcNativePlayerUIKit
  import Testing

  extension SwitchPlayer {
    /// A switch in pure colours, whatever its theme.
    static func paintedToggle(isOn: Bool) -> AnyRemoteView {
      AnyRemoteView(
        toggle(isOn: isOn)
          .environment(\.appleTheme.toggleOn, Paint.green.remote)
          .environment(\.appleTheme.toggleOff, Paint.green.remote)
          .environment(\.appleTheme.thumb, Paint.red.remote))
    }
  }

  /// A picture of one switch by the AppKit player, in the three pure colours: a green track and a
  /// red thumb on a blue row.
  struct SwitchPicture {
    /// The row stands before the document's end, which would cut the switch.
    static let rowWidth = 150.0
    private static let documentWidth = 160.0
    private static let documentHeight = 40.0
    private static let bytesPerPixel = 4

    private let bytes: [UInt8]
    private let width: Int
    private let height: Int

    @MainActor init(
      in theme: SwitchTheme, isOn: Bool, scale: Int, writing lengths: [String: Double] = [:],
      changing change: (AnyRemoteView) -> AnyRemoteView = { $0 }
    ) throws {
      let row = theme.applied(to: change(SwitchPlayer.paintedToggle(isOn: isOn)))
        .frame(width: RemoteFloat(Self.rowWidth)).background(Paint.blue.remote)
      try self.init(
        RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) { row },
        width: Self.documentWidth, height: Self.documentHeight, scale: scale, writing: lengths)
    }

    @MainActor init(
      _ document: RemoteDocument, width documentWidth: Double, height documentHeight: Double,
      scale: Int, writing lengths: [String: Double] = [:]
    ) throws {
      let width = Int(documentWidth) * scale
      let height = Int(documentHeight) * scale
      let png = try NativeAppKitWindowController.renderPNG(
        data: document.encodedData(), pixelWidth: width, pixelHeight: height,
        density: CGFloat(scale), namedValues: lengths.mapValues { .float(Float($0)) })
      let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let bytesPerRow = width * Self.bytesPerPixel
      var drawn = [UInt8](repeating: 0, count: bytesPerRow * height)
      try drawn.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
      bytes = drawn
      self.width = width
      self.height = height
    }

    /// The pure colour that the pixel is nearest to, or `nil` outside the picture.
    func paint(column: Int, row: Int) -> Paint? {
      guard (0..<width).contains(column), (0..<height).contains(row) else { return nil }

      let offset = (row * width + column) * Self.bytesPerPixel
      let halfChannel: UInt8 = 128
      let channels = bytes[offset..<offset + Paint.allCases.count].map { $0 >= halfChannel }
      return channels.filter { $0 }.count == 1
        ? channels.firstIndex(of: true).flatMap(Paint.init(rawValue:)) : nil
    }

    /// The smallest boxes, in pixels, around the track with its thumb and around the thumb.
    func boxes() throws -> (track: PartFrame, thumb: PartFrame) {
      var track = CGRect.null
      var thumb = CGRect.null
      for row in 0..<height {
        for column in 0..<width {
          let paint = paint(column: column, row: row)
          guard paint == .green || paint == .red else { continue }

          let pixel = CGRect(x: column, y: row, width: 1, height: 1)
          track = track.union(pixel)
          if paint == .red { thumb = thumb.union(pixel) }
        }
      }
      try #require(!thumb.isNull)
      return (PartFrame(track), PartFrame(thumb))
    }

    /// The colours in the corners of `box`, and in the middle of each of its sides.
    func edgePaints(of box: PartFrame) -> (corners: [Paint?], middles: [Paint?]) {
      let (left, right) = (Int(box.x), Int(box.maxX) - 1)
      let (top, bottom) = (Int(box.y), Int(box.maxY) - 1)
      let (middleColumn, middleRow) = (Int(box.x + box.width / 2), Int(box.middleY))
      return (
        [(left, top), (right, top), (left, bottom), (right, bottom)].map(paint),
        [(left, middleRow), (right, middleRow), (middleColumn, top), (middleColumn, bottom)]
          .map(paint)
      )
    }
  }
#endif
