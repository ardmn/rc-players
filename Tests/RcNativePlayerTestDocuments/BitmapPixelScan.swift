#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  extension NSBitmapImageRep {
    /// The positions of the pixels whose colour `matches` accepts, row by row from the top.
    ///
    /// The pixel-measuring render tests of both AppKit suites read a capture through this one scan.
    public func pixelPositions(where matches: (NSColor) -> Bool) -> [(x: Int, y: Int)] {
      (0..<pixelsHigh).flatMap { y in
        (0..<pixelsWide).compactMap { x in
          colorAt(x: x, y: y).flatMap { matches($0) ? (x: x, y: y) : nil }
        }
      }
    }
  }
#endif
