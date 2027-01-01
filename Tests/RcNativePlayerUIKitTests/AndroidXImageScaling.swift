import CoreGraphics

/// Where a picture stands in its content box, in whole pixels from the corner of the box.
///
/// Ported (Apache License 2.0) for the places that have no printed row:
/// https://github.com/androidx/androidx/blob/81a15b38f0c7/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/ImageScaling.java#L134-L232
enum AndroidXImageScaling {
  /// `boxSize` is in pixels. Every cast to `Int` and every whole division is the reference's.
  static func picture(_ bitmap: BitmapSize, in boxSize: CGSize, _ scale: ImageScale) -> CGRect {
    let (width, height) = (Float(boxSize.width), Float(boxSize.height))
    let (boxWidth, boxHeight) = (Int(width), Int(height))
    let heightAtBoxWidth = boxWidth * bitmap.height / bitmap.width
    let widthAtBoxHeight = boxHeight * bitmap.width / bitmap.height
    // Compared before the cast: a fraction of the box can decide which side is the longer one.
    let bitmapAcross = Float(bitmap.width) * height
    let boxAcross = width * Float(bitmap.height)

    let (pictureWidth, pictureHeight): (Int, Int) =
      switch scale {
      // `ImageLayout` passes the scale factor 1.
      case .none, .fixedScale: (bitmap.width, bitmap.height)
      case .inside where boxHeight > bitmap.height && boxWidth > bitmap.width:
        (bitmap.width, bitmap.height)
      case .inside, .fit:
        bitmapAcross > boxAcross ? (boxWidth, heightAtBoxWidth) : (widthAtBoxHeight, boxHeight)
      case .crop:
        bitmapAcross < boxAcross ? (boxWidth, heightAtBoxWidth) : (widthAtBoxHeight, boxHeight)
      case .fillWidth: (boxWidth, heightAtBoxWidth)
      case .fillHeight: (widthAtBoxHeight, boxHeight)
      case .fillBounds: (boxWidth, boxHeight)
      }

    return CGRect(
      x: (boxWidth - pictureWidth) / 2, y: (boxHeight - pictureHeight) / 2, width: pictureWidth,
      height: pictureHeight)
  }
}

extension ImagePlace {
  /// The place in pixels of a page that has `pixelsPerPoint` of them, where the picture is a whole
  /// number of pixels long and from its box. A pixel of the bitmap is a point of the document, so a
  /// picture of its own size has `pixelsPerPoint` times as many pixels of the page.
  init(_ bitmap: BitmapSize, in box: CGRect, _ scale: ImageScale, pixelsPerPoint: Int) {
    let density = CGFloat(pixelsPerPoint)
    let boxInPixels = box.applying(CGAffineTransform(scaleX: density, y: density))
    let bitmapInPixels = BitmapSize(
      width: bitmap.width * pixelsPerPoint, height: bitmap.height * pixelsPerPoint)
    self.init(
      bitmap: bitmap, box: boxInPixels,
      picture: AndroidXImageScaling.picture(bitmapInPixels, in: boxInPixels.size, scale)
        .offsetBy(dx: boxInPixels.minX, dy: boxInPixels.minY))
  }

  /// `ImageScaling` drops the last part of a pixel of a side that fills its box, which leaves a line of
  /// background before the next picture. SwiftUI's `Image.resizable()` does not, nor does the player.
  func reachingTheEdges(scaledBy scale: ImageScale) -> ImagePlace {
    switch scale {
    case .none, .fixedScale, .crop: return self
    case .inside, .fillWidth, .fillHeight, .fit, .fillBounds: break
    }

    var place = self
    if picture.width == box.width.rounded(.down) { place.picture.size.width = box.width }
    if picture.height == box.height.rounded(.down) { place.picture.size.height = box.height }
    return place
  }

  /// Each edge on the nearest pixel.
  var onWholePixels: ImagePlace {
    ImagePlace(bitmap: bitmap, box: Self.wholePixels(box), picture: Self.wholePixels(picture))
  }

  private static func wholePixels(_ rect: CGRect) -> CGRect {
    let (minX, minY) = (rect.minX.rounded(), rect.minY.rounded())
    return CGRect(
      x: minX, y: minY, width: rect.maxX.rounded() - minX, height: rect.maxY.rounded() - minY)
  }
}
