/// A drawn colour as the screen shows it over an opaque background, a byte a channel.
struct ScreenColor {
  let channels: [Int]

  private static let widestByte: UInt32 = 0xFF
  /// Where red, green and blue stand in a word.
  private static let channelShifts: [UInt32] = [16, 8, 0]

  /// Over an opaque `background`, `0xRRGGBB`.
  init(_ argb: UInt32, overRGB background: UInt32) {
    let opacity = Double(argb >> 24) / Double(Self.widestByte)
    channels = Self.channelShifts.map { shift in
      let front = Double((argb >> shift) & Self.widestByte)
      let back = Double((background >> shift) & Self.widestByte)
      return Int((back + (front - back) * opacity).rounded())
    }
  }

  /// Over a plain screen: white in light, black in dark.
  init(_ argb: UInt32, over appearance: ThemeAppearance) {
    self.init(argb, overRGB: appearance == .light ? 0xFFFFFF : 0x000000)
  }

  var rgb: UInt32 { channels.reduce(0) { $0 << 8 | UInt32($1) } }

  /// The widest difference of a channel from `other`, `0xRRGGBB`.
  func distance(to other: UInt32) -> Int {
    let others = ScreenColor(Self.widestByte << 24 | other, overRGB: 0).channels
    return zip(channels, others).map { abs($0 - $1) }.max() ?? 0
  }
}
