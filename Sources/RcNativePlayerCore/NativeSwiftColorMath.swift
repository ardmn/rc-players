import Foundation

/// The colour arithmetic of colour expressions and colour attributes, as AndroidX computes it.
enum NativeSwiftColorMath {
  static func colorAttribute(_ type: Int, of color: UInt32) -> Float {
    let red = Float((color >> 16) & 0xff) / AndroidXColorMath.maximum
    let green = Float((color >> 8) & 0xff) / AndroidXColorMath.maximum
    let blue = Float(color & 0xff) / AndroidXColorMath.maximum
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    switch type {
    case NativeSwiftColorAttributeType.hue:
      let sector: Float
      if maximum == minimum { sector = 0 }
      else if maximum == red { sector = (green - blue) / delta }
      else if maximum == green { sector = (blue - red) / delta + 2 }
      else { sector = (red - green) / delta + 4 }
      var hue = (sector * 60).truncatingRemainder(dividingBy: 360)
      if hue < 0 { hue += 360 }
      return hue / 360
    case NativeSwiftColorAttributeType.saturation: return maximum == minimum ? 0 : delta / maximum
    case NativeSwiftColorAttributeType.brightness: return maximum
    case NativeSwiftColorAttributeType.red: return red
    case NativeSwiftColorAttributeType.green: return green
    case NativeSwiftColorAttributeType.blue: return blue
    default: return Float((color >> 24) & 0xff) / AndroidXColorMath.maximum
    }
  }

  /// AndroidX `Utils.interpolateColor`, as the Kotlin player's `RcColorEvaluator.interpolate`
  /// computes it: each colour channel mixed in linear light (gamma 2.2, in Double), alpha mixed
  /// straight, and every result truncated to a byte, not rounded.
  static func interpolateColor(_ first: UInt32, _ second: UInt32, tween: Float) -> UInt32 {
    if tween.isNaN || tween == 0 { return first }
    if tween == 1 { return second }
    func linearChannel(_ color: UInt32, shift: UInt32) -> Float {
      let channel = Float((color >> shift) & 0xff) / AndroidXColorMath.maximum
      return Float(pow(Double(channel), AndroidXColorMath.gamma))
    }
    func truncatedByte(_ value: Float) -> UInt32 {
      // `Float.toInt()`: NaN is 0, and the clamp bounds the rest.
      guard !value.isNaN else { return 0 }
      return UInt32(value.clamped(to: 0...AndroidXColorMath.maximum))
    }
    /// `from` moved `tween` of the way to `to`.
    func mix(_ from: Float, _ to: Float) -> Float { from + tween * (to - from) }
    func mixedChannel(_ shift: UInt32) -> UInt32 {
      let mixed = mix(linearChannel(first, shift: shift), linearChannel(second, shift: shift))
      let encoded = Float(pow(Double(mixed), 1 / AndroidXColorMath.gamma))
      return truncatedByte(encoded * AndroidXColorMath.maximum)
    }
    let firstAlpha = Float(first >> 24) / AndroidXColorMath.maximum
    let secondAlpha = Float(second >> 24) / AndroidXColorMath.maximum
    let alpha = truncatedByte(mix(firstAlpha, secondAlpha) * AndroidXColorMath.maximum)
    return alpha << 24 | mixedChannel(16) << 16 | mixedChannel(8) << 8 | mixedChannel(0)
  }

  /// A colour byte, clamped rather than converted.
  ///
  /// `Int(value)` traps for a non-finite or out-of-range float, and a document is free to compute a
  /// channel from expressions this player cannot bound — a structure-aware mutant found exactly
  /// that. A colour is not worth failing a frame over, so a non-finite channel saturates instead.
  static func argbColor(alpha: Float, red: Float, green: Float, blue: Float) -> UInt32 {
    func byte(_ value: Float) -> UInt32 {
      guard value.isFinite else { return value > 0 ? UInt32(AndroidXColorMath.maximum) : 0 }
      return UInt32((value.clamped(to: 0...1) * AndroidXColorMath.maximum).rounded())
    }
    return byte(alpha) << 24 | byte(red) << 16 | byte(green) << 8 | byte(blue)
  }

  static func hsvColor(
    alpha: Float, hue: Float, saturation: Float, brightness: Float
  ) -> UInt32 {
    guard hue.isFinite, saturation.isFinite, brightness.isFinite else {
      return argbColor(alpha: alpha, red: 0, green: 0, blue: 0)
    }
    // Wrapped into [0, 1) before the sector is taken, because `Int(hue * 6)` traps on a hue a
    // document computed beyond Float's integral range.
    let wrapped = hue - floorf(hue)
    let section = Int(wrapped * 6)
    let fraction = wrapped * 6 - Float(section)
    let p = brightness * (1 - saturation)
    let q = brightness * (1 - fraction * saturation)
    let t = brightness * (1 - (1 - fraction) * saturation)
    let rgb: (Float, Float, Float)
    switch section {
    case 0: rgb = (brightness, t, p)
    case 1: rgb = (q, brightness, p)
    case 2: rgb = (p, brightness, t)
    case 3: rgb = (p, q, brightness)
    case 4: rgb = (t, p, brightness)
    case 5: rgb = (brightness, p, q)
    default: rgb = (0, 0, 0)
    }
    return argbColor(alpha: alpha, red: rgb.0, green: rgb.1, blue: rgb.2)
  }
}

/// The colour arithmetic constants AndroidX's `Utils` and `ColorExpression` use.
enum AndroidXColorMath {
  /// A channel's largest byte, which a normalised channel is scaled by (`Utils.java:253`).
  static let maximum: Float = 255
  /// The display gamma an interpolation mixes in linear light under (`Utils.java:253`).
  static let gamma = 2.2
  /// The fixed-point scale of `ARGB` mode's alpha, in the mode word's high half
  /// (`ColorExpression.java:464`).
  static let argbAlphaScale: Float = 1024
}
