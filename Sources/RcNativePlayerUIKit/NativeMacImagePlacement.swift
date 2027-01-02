#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// Where a scale type puts a whole picture in the box of its component.
  struct NativeMacImagePlacement {
    /// Of the picture, in its own points.
    let ownSize: CGSize
    /// Of the box, in points.
    let box: CGSize
    let scaleType: Int
    /// Counts for the fixed scale only.
    let scaleFactor: CGFloat

    /// In whole points: a page of a PDF has no pixels, so none that a thinner picture could be less
    /// than.
    var placeOnPage: CGRect {
      let place = placeOfWholePicture(unitsPerPoint: 1)
      return place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1, inWholeUnits: false) : place
    }

    /// A thin picture that has not one of a small drawing's pixels is in whole points.
    func placeInDrawing(pixelsPerPoint: CGFloat) -> CGRect {
      let place = placeOfWholePicture(unitsPerPoint: pixelsPerPoint)
      return pixelsPerPoint < 1 && place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    func placeOnScreen(pixelsPerPoint: CGFloat) -> CGRect {
      pixelsPerPoint > 0 ? placeOfWholePicture(unitsPerPoint: pixelsPerPoint) : .zero
    }

    /// Nobody knows the pixels that the layers will be drawn into, so a scaled picture is not rounded.
    /// One of its own size stays sharp in whole points.
    var placeWithoutWindow: CGRect {
      let place = placeOfWholePicture(unitsPerPoint: 1, inWholeUnits: false)
      return place.size == ownSize ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    /// Where `ImageScaling` puts the picture from the corner of its box, in whole pixels of a screen
    /// or a drawing, or in whole points.
    func placeOfWholePicture(unitsPerPoint: CGFloat, inWholeUnits: Bool = true) -> CGRect {
      let room = CGSize(width: box.width * unitsPerPoint, height: box.height * unitsPerPoint)
      var place = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: ownSize),
        destination: CGRect(origin: .zero, size: room),
        scaleType: scaleType, scaleFactor: scaleFactor,
        cutsToWholePixels: inWholeUnits, roomRounding: Self.roomRounding * unitsPerPoint,
        ownScale: unitsPerPoint)
      if inWholeUnits, !place.isEmpty {
        // Cut to whole units it would end before its box, and leave a line of the background before
        // the picture beside it.
        let fills = filledSides
        if fills.across, place.width < room.width {
          (place.origin.x, place.size.width) = (0, room.width)
        }
        if fills.down, place.height < room.height {
          (place.origin.y, place.size.height) = (0, room.height)
        }
      }
      return CGRect(
        x: place.minX / unitsPerPoint, y: place.minY / unitsPerPoint,
        width: place.width / unitsPerPoint, height: place.height / unitsPerPoint)
    }

    /// The sides of the box that the scale type makes the picture as long as, whatever the density.
    /// A crop is cut by its box instead.
    private var filledSides: (across: Bool, down: Bool) {
      let (width, height) = (ownSize.width, ownSize.height)
      let (pictureAcross, boxAcross) = (width * box.height, box.width * height)
      let longer = max(pictureAcross, boxAcross)
      let areAlike = min(pictureAcross, boxAcross) >= longer * (1 - Self.roundingOfProportion)
      let isAsWide = areAlike || pictureAcross > boxAcross
      let isAsHigh = areAlike || pictureAcross < boxAcross
      switch scaleType {
      case NativeSwiftImageScaleType.fillBounds: return (true, true)
      case NativeSwiftImageScaleType.fitWidth: return (true, isAsHigh)
      case NativeSwiftImageScaleType.fitHeight: return (isAsWide, true)
      case NativeSwiftImageScaleType.fit: return (isAsWide, isAsHigh)
      case NativeSwiftImageScaleType.inside:
        let hasOwnSize = width < box.width && height < box.height
        return hasOwnSize ? (false, false) : (isAsWide, isAsHigh)
      default: return (false, false)
      }
    }

    /// AndroidX rounds a room to `Float` at each share and padding: below 2048 points by 1/16384 at
    /// most. This is for eight of them.
    private static let roomRounding: CGFloat = 8 / 16_384

    /// What a few lengths kept as `Float` leave between a picture and a box of its proportion.
    private static let roundingOfProportion = CGFloat(8 * Float.ulpOfOne)
  }
#endif
