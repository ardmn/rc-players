#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics

  /// A frame in numbers of one type, which `#expect` compares with a test's own.
  struct PartFrame: Equatable, CustomStringConvertible {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var middleY: Double { y + height / 2 }

    var description: String { "x \(x)...\(maxX), y \(y)...\(maxY)" }

    init(x: Double, y: Double, width: Double, height: Double) {
      self.x = Self.rounded(x)
      self.y = Self.rounded(y)
      self.width = Self.rounded(width)
      self.height = Self.rounded(height)
    }

    init(_ frame: CGRect) {
      self.init(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
    }

    /// The wire carries 32-bit floats, so lengths are compared to a thousandth of a point.
    private static func rounded(_ length: Double) -> Double {
      let stepsPerPoint = 1000.0
      return (length * stepsPerPoint).rounded() / stepsPerPoint
    }

    func moved(byX x: Double, y: Double = 0) -> PartFrame {
      PartFrame(x: self.x + x, y: self.y + y, width: width, height: height)
    }

    static func * (points: PartFrame, scale: Double) -> PartFrame {
      PartFrame(
        x: points.x * scale, y: points.y * scale, width: points.width * scale,
        height: points.height * scale)
    }
  }
#endif
