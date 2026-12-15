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

  /// The darkest of the pixel's three colour channels.
  func darkestChannel(x: Int, y: Int) -> Int {
    let offset = (y * width + x) * 4
    return Int(min(bytes[offset], bytes[offset + 1], bytes[offset + 2]))
  }

  func isDocumentWhite(x: Int, y: Int) -> Bool { darkestChannel(x: x, y: y) >= documentWhite }

  /// The longest run of document-white pixels in row `y`.
  func longestWhiteRun(y: Int) -> (start: Int, length: Int) {
    var runStart = 0
    var longest = (start: 0, length: 0)
    for x in 0...width {
      // `x == width` closes a run that reaches the right edge.
      if x < width, isDocumentWhite(x: x, y: y) { continue }
      if x - runStart > longest.length { longest = (runStart, x - runStart) }
      runStart = x + 1
    }
    return longest
  }

  /// The white document surface: the box around the rows with a white run of at least
  /// `minimumDocumentRunShare` of the screen, so no iPad layout or runtime is assumed.
  func documentBounds() -> DocumentBounds? {
    let minimumRun = Int(Double(width) * minimumDocumentRunShare)
    var minX = width
    var maxX = 0
    var rows: [Int] = []
    for y in 0..<height {
      let longest = longestWhiteRun(y: y)
      guard longest.length >= minimumRun else { continue }
      rows.append(y)
      minX = min(minX, longest.start)
      maxX = max(maxX, longest.start + longest.length)
    }
    guard let top = rows.first, let bottom = rows.last else { return nil }
    return DocumentBounds(x: minX..<maxX, y: top..<(bottom + 1))
  }

  /// Whether the pixel's summed channel difference from `other` is past compression noise.
  func differs(from other: Screenshot, x: Int, y: Int) -> Bool {
    let offset = (y * width + x) * 4
    let difference = (0..<3).reduce(0) {
      $0 + abs(Int(bytes[offset + $1]) - Int(other.bytes[offset + $1]))
    }
    return difference > changeThreshold
  }
}

struct DocumentBounds: Equatable {
  let x: Range<Int>
  let y: Range<Int>

  var area: Int { x.count * y.count }
}

/// The lowest channel value of the document's own white background.
let documentWhite = 245
/// The share of the screen width a white run must span to be document, not host chrome or text.
let minimumDocumentRunShare = 0.25
/// The most of the document box that ink may cover; more means the box also took in host chrome.
let maximumInkShare = 0.1
/// A pixel darker than this in any channel is document ink (the progress arc), not background.
let inkThreshold = 238
/// The summed RGB difference above which a pixel counts as changed, past compression noise.
let changeThreshold = 30
/// The fewest ink pixels in each capture that mean the progress indicator is on screen.
let minimumInk = 100
/// The fewest changed document pixels that mean the indicator moved between the captures.
let minimumChanged = 25

let first = Screenshot(path: CommandLine.arguments[1])
let second = Screenshot(path: CommandLine.arguments[2])
guard first.width == second.width, first.height == second.height else {
  fatalError("animation screenshots have different dimensions")
}
// A pair across the launch screen or a host reflow changes pixels without any animation, so motion
// counts only when both captures show the same document surface.
guard let document = first.documentBounds(), document == second.documentBounds() else {
  fputs("native animation not visible: no document surface at one place in both captures\n", stderr)
  exit(1)
}

var firstInk = 0
var secondInk = 0
var changed = 0
var hostChanged = 0
for y in 0..<first.height {
  for x in 0..<first.width {
    guard document.x.contains(x), document.y.contains(y) else {
      if first.differs(from: second, x: x, y: y) { hostChanged += 1 }
      continue
    }
    if first.darkestChannel(x: x, y: y) < inkThreshold { firstInk += 1 }
    if second.darkestChannel(x: x, y: y) < inkThreshold { secondInk += 1 }
    if first.differs(from: second, x: x, y: y) { changed += 1 }
  }
}

let counts =
  "ink=\(firstInk)/\(secondInk), changed=\(changed), host chrome changed=\(hostChanged), "
  + "document=\(document.x)x\(document.y)"
// Two white host regions would give one box that spans the animated backdrop between them.
guard Double(max(firstInk, secondInk)) <= Double(document.area) * maximumInkShare else {
  fputs(
    "native animation not visible: the document box is not one white surface (\(counts))\n",
    stderr)
  exit(1)
}
guard min(firstInk, secondInk) > minimumInk, changed > minimumChanged else {
  fputs("native animation not visible or not moving (\(counts))\n", stderr)
  exit(1)
}
print("native UIKit animation: ok (\(counts))")
