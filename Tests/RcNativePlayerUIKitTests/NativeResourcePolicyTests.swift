import CoreGraphics
import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

@Suite struct NativeResourcePolicyTests {
  @Test func resourcePolicy() throws {
    var total = 0
    let limits = RemoteComposeNativeResourceLimits(
      maximumResourceBytes: 16,
      maximumTotalBytes: 24,
      maximumImageDimension: 8,
      maximumDecodedPixels: 32,
      maximumDecodedImageBytes: 64,
      maximumResourceCount: 2)
    try NativeResourcePolicy.validate(
      id: 1, byteCount: 12, width: 4, height: 4, runningTotal: &total, limits: limits)
    #expect(total == 12)
    let reference = try NativeResourcePolicy.reference(from: Data("image.png".utf8), id: 1)
    #expect(reference == "image.png")
    try NativeResourcePolicy.validateUniqueIDs([1, 2])

    expect(.resourceTooLarge(id: 2, actual: 17, maximum: 16)) { runningTotal in
      try NativeResourcePolicy.validate(
        id: 2, byteCount: 17, width: 1, height: 1, runningTotal: &runningTotal,
        limits: limits)
    }
    expect(.decodedImageTooLarge(id: 3, pixels: 40, maximum: 32)) { runningTotal in
      try NativeResourcePolicy.validate(
        id: 3, byteCount: 1, width: 5, height: 8, runningTotal: &runningTotal,
        limits: limits)
    }
    expect(.totalTooLarge(actual: 25, maximum: 24), initialTotal: 12) { runningTotal in
      try NativeResourcePolicy.validate(
        id: 4, byteCount: 13, width: 1, height: 1, runningTotal: &runningTotal,
        limits: limits)
    }
    expectError(.invalidDimensions(id: 5, width: 0, height: 1)) {
      var runningTotal = 0
      try NativeResourcePolicy.validate(
        id: 5, byteCount: 1, width: 0, height: 1, runningTotal: &runningTotal,
        limits: limits)
    }
    expectError(.invalidReference(id: 6)) {
      _ = try NativeResourcePolicy.reference(from: Data([0xff]), id: 6)
    }
    expectError(.duplicateResource(id: 7)) {
      try NativeResourcePolicy.validateUniqueIDs([7, 8, 7])
    }
    expectError(.invalidLimits) {
      try NativeResourcePolicy.validate(
        limits: RemoteComposeNativeResourceLimits(maximumDecodedImageBytes: 0))
    }

    let originalFont = try NativeTestFixtures.data("fonts/Roboto-Regular.ttf")
    // A trailing padding byte preserves the valid font and PostScript name while making the
    // registration data differ, exercising replacement after the previous registry is gone.
    let replacementFont = originalFont + Data([0])
    func registerAndRelease(_ data: Data) throws {
      let registry = NativeFontRegistry(countLimit: 1)
      let name = try registry.register(data: data, id: 1)
      #expect(name == "Roboto-Regular")
    }
    try registerAndRelease(originalFont)
    let replacementRegistry = NativeFontRegistry(countLimit: 1)
    let replacementName = try replacementRegistry.register(data: replacementFont, id: 2)
    #expect(replacementName == "Roboto-Regular")
    replacementRegistry.reset()

    let fit = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: 200, height: 100),
      destination: CGRect(x: 10, y: 20, width: 100, height: 100),
      scaleType: 4,
      scaleFactor: 1)
    #expect(fit == CGRect(x: 10, y: 45, width: 100, height: 50))
    let crop = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: 200, height: 100),
      destination: CGRect(x: 10, y: 20, width: 100, height: 100),
      scaleType: 5,
      scaleFactor: 1)
    #expect(crop == CGRect(x: -40, y: 20, width: 200, height: 100))
    let huge = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: 2, height: 1),
      destination: CGRect(x: 0, y: 0, width: 1e100, height: 1e100),
      scaleType: 4,
      scaleFactor: 1)
    #expect(huge.width.isFinite && huge.height.isFinite)
    #expect(
      NativeImageGeometry.destination(
        source: CGRect(x: 0, y: 0, width: 2, height: 1),
        destination: CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 1),
        scaleType: 6,
        scaleFactor: 1) == .zero)
  }

  /// `ImageScaling.adjustDrawToType` (ImageScaling.java:134-232) computes each size and offset in
  /// `int`: a 3×2 bitmap fit into 100×101 is 100 × 2 / 3 = 66 high, centred (101 − 66) / 2 = 17
  /// down, not 66.67 at 17.17.
  @Test func aFitBitmapIsSizedAndCentredInWholePixels() {
    let width = 100
    let height = 101
    let bitmap = CGRect(x: 0, y: 0, width: 3, height: 2)
    let wholePixelFit = CGRect(x: 0, y: 17, width: width, height: 66)

    let fit = NativeImageGeometry.destination(
      source: bitmap, destination: CGRect(x: 0, y: 0, width: width, height: height),
      scaleType: NativeSwiftImageScaleType.fit, scaleFactor: 1)

    #expect(fit == wholePixelFit)
  }

  /// A fixed scale truncates too: a 3-pixel bitmap at 1.5× is `(int) 4.5` = 4 wide, centred
  /// (11 − 4) / 2 = 3 in.
  @Test func aFixedScaleBitmapIsSizedAndCentredInWholePixels() {
    let side = 11
    let bitmapSide = 3
    let scaleFactor: CGFloat = 1.5
    let wholePixelPlacement = CGRect(x: 3, y: 3, width: 4, height: 4)

    let fixed = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: bitmapSide, height: bitmapSide),
      destination: CGRect(x: 0, y: 0, width: side, height: side),
      scaleType: NativeSwiftImageScaleType.fixed, scaleFactor: scaleFactor)

    #expect(fixed == wholePixelPlacement)
  }

  /// `ImageScaling` picks the dominant side from the `float` destination
  /// (`sw * height > width * sh`, ImageScaling.java:190): a 3×2 bitmap in 7.9×5 is height
  /// dominated (15 < 15.8), so it is 5 × 3 / 2 = 7 wide and 5 high, not 7 × 2 / 3 = 4 high.
  @Test func aFitBitmapPicksItsDominantSideFromTheUnroundedDestination() {
    let bitmap = CGRect(x: 0, y: 0, width: 3, height: 2)
    let destination = CGRect(x: 0, y: 0, width: 7.9, height: 5)
    let heightDominatedFit = CGRect(x: 0, y: 0, width: 7, height: 5)

    let fit = NativeImageGeometry.destination(
      source: bitmap, destination: destination, scaleType: NativeSwiftImageScaleType.fit,
      scaleFactor: 1)

    #expect(fit == heightDominatedFit)
  }

  /// `(int) (sw * mScaleFactor)` multiplies in `float` (ImageScaling.java:215-216): a 10-pixel
  /// bitmap at 0.7f is exactly 7 wide, centred (10 − 7) / 2 = 1 in, where `Double` gives 6.99… = 6.
  @Test func aFixedScaleMultipliesInSinglePrecision() {
    let side = 10
    let scaleFactorInexactInFloat = CGFloat(Float(0.7))
    let singlePrecisionPlacement = CGRect(x: 1, y: 1, width: 7, height: 7)

    let fixed = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: side, height: side),
      destination: CGRect(x: 0, y: 0, width: side, height: side),
      scaleType: NativeSwiftImageScaleType.fixed, scaleFactor: scaleFactorInexactInFloat)

    #expect(fixed == singlePrecisionPlacement)
  }

  /// Java's `(int)` cast saturates: a 3-pixel bitmap at a 1e30 fixed scale is `Integer.MAX_VALUE`
  /// wide, centred (11 − MAX_VALUE) / 2 in, so AndroidX draws it hugely magnified, not nothing.
  @Test func aFixedScalePastAnIntSaturatesAsAnIntCastDoes() {
    let side = 11
    let bitmapSide = 3
    let scaleFactorPastAnInt: CGFloat = 1e30
    let largestInt = CGFloat(Int32.max)
    let centredOffset = ((CGFloat(side) - largestInt) / 2).rounded(.towardZero)
    let saturatedPlacement = CGRect(
      x: centredOffset, y: centredOffset, width: largestInt, height: largestInt)

    let fixed = NativeImageGeometry.destination(
      source: CGRect(x: 0, y: 0, width: bitmapSide, height: bitmapSide),
      destination: CGRect(x: 0, y: 0, width: side, height: side),
      scaleType: NativeSwiftImageScaleType.fixed, scaleFactor: scaleFactorPastAnInt)

    #expect(fixed == saturatedPlacement)
  }

  private func expect(
    _ expected: RemoteComposeNativeResourceError,
    initialTotal: Int = 0,
    sourceLocation: SourceLocation = #_sourceLocation,
    operation: (inout Int) throws -> Void
  ) {
    var total = initialTotal
    do {
      try operation(&total)
      Issue.record("expected \(expected)", sourceLocation: sourceLocation)
    } catch let error as RemoteComposeNativeResourceError {
      #expect(error == expected, sourceLocation: sourceLocation)
    } catch {
      Issue.record("unexpected error: \(error)", sourceLocation: sourceLocation)
    }
  }

  private func expectError(
    _ expected: RemoteComposeNativeResourceError,
    sourceLocation: SourceLocation = #_sourceLocation,
    operation: () throws -> Void
  ) {
    do {
      try operation()
      Issue.record("expected \(expected)", sourceLocation: sourceLocation)
    } catch let error as RemoteComposeNativeResourceError {
      #expect(error == expected, sourceLocation: sourceLocation)
    } catch {
      Issue.record("unexpected error: \(error)", sourceLocation: sourceLocation)
    }
  }
}
