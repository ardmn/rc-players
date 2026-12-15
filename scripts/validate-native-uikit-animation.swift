import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 3 else {
  fatalError("usage: validate-native-uikit-animation.swift first.png second.png")
}

struct Screenshot {
  let width: Int
  let height: Int
  let bytes: [UInt8]

  init(path: String) {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let source = CGImageSourceCreateWithURL(url, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("could not decode \(path)") }
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    guard
      let context = CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("could not allocate screenshot bitmap") }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    width = image.width
    height = image.height
    self.bytes = bytes
  }

  func rgb(x: Int, y: Int) -> [Int] {
    let offset = (y * width + x) * 4
    return (0..<3).map { Int(bytes[offset + $0]) }
  }

  /// The darkest of the pixel's three colour channels.
  func darkestChannel(x: Int, y: Int) -> Int {
    let offset = (y * width + x) * 4
    return Int(min(bytes[offset], bytes[offset + 1], bytes[offset + 2]))
  }

  func isDocumentWhite(x: Int, y: Int) -> Bool { darkestChannel(x: x, y: y) >= documentWhite }

  /// The white document surface: the rows whose longest white run spans a quarter of the screen.
  /// Neither the host chrome nor its text has such a run, so this finds the document on every
  /// iPad layout and runtime instead of assuming where the host places it.
  func documentBounds() -> (x: Range<Int>, y: Range<Int>)? {
    let minimumRun = width / 4
    var minX = width
    var maxX = 0
    var rows: [Int] = []
    for y in 0..<height {
      var runStart = 0
      var longest = (start: 0, length: 0)
      for x in 0...width {
        if x < width, isDocumentWhite(x: x, y: y) { continue }
        if x - runStart > longest.length { longest = (runStart, x - runStart) }
        runStart = x + 1
      }
      guard longest.length >= minimumRun else { continue }
      rows.append(y)
      minX = min(minX, longest.start)
      maxX = max(maxX, longest.start + longest.length)
    }
    guard let top = rows.first, let bottom = rows.last else { return nil }
    return (minX..<maxX, top..<(bottom + 1))
  }
}

/// The lowest channel value of the document's own white background.
let documentWhite = 245
/// A pixel darker than this in any channel is document ink (the progress arc), not background.
let inkThreshold = 238
/// The summed RGB difference above which a pixel counts as changed, past compression noise.
let changeThreshold = 30
/// The fewest ink pixels that mean the progress indicator is on screen.
let minimumInk = 100
/// The fewest changed document pixels that mean the indicator moved between the captures.
let minimumChanged = 25

let first = Screenshot(path: CommandLine.arguments[1])
let second = Screenshot(path: CommandLine.arguments[2])
guard first.width == second.width, first.height == second.height else {
  fatalError("animation screenshots have different dimensions")
}
guard let document = first.documentBounds() else {
  fputs("native animation not visible: no document surface in the first capture\n", stderr)
  exit(1)
}

func isChanged(x: Int, y: Int) -> Bool {
  zip(first.rgb(x: x, y: y), second.rgb(x: x, y: y)).reduce(0) { $0 + abs($1.0 - $1.1) }
    > changeThreshold
}

var ink = 0
var changed = 0
var hostChanged = 0
for y in 0..<first.height {
  for x in 0..<first.width {
    guard document.x.contains(x), document.y.contains(y) else {
      if isChanged(x: x, y: y) { hostChanged += 1 }
      continue
    }
    if first.darkestChannel(x: x, y: y) < inkThreshold
      || second.darkestChannel(x: x, y: y) < inkThreshold
    {
      ink += 1
    }
    if isChanged(x: x, y: y) { changed += 1 }
  }
}

let counts = "ink=\(ink), changed=\(changed), host chrome changed=\(hostChanged)"
guard ink > minimumInk, changed > minimumChanged else {
  fputs("native animation not visible or not moving (\(counts))\n", stderr)
  exit(1)
}
print("native UIKit animation: ok (\(counts))")
