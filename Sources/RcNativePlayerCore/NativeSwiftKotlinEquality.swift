/// Equality as Kotlin's `equals` decides it, for every "unchanged?" check that must agree with the
/// Kotlin player: a host value, a reopen's seed, a redraw.
@_spi(RemoteComposeController)
public enum NativeSwiftKotlinEquality {
  /// `String.equals` for valid Unicode, unlike Swift's `==`, which equates "é" with "e" + U+0301;
  /// a bridged `NSString`'s lone surrogate reads as U+FFFD. Per drawn text on the main thread:
  /// O(n) in its UTF-8 bytes (tens), O(1) for native strings of unequal length.
  public static func sameCodeUnits(_ lhs: String, _ rhs: String) -> Bool {
    guard lhs.utf8.count == rhs.utf8.count else { return false }

    let contiguousBytesEqual = lhs.utf8.withContiguousStorageIfAvailable { lhsBytes in
      rhs.utf8.withContiguousStorageIfAvailable { rhsBytes in lhsBytes.elementsEqual(rhsBytes) }
    }
    // Either string is a bridged `NSString` without contiguous UTF-8 when an answer is missing.
    switch contiguousBytesEqual {
    case .some(.some(let bytesEqual)): return bytesEqual
    case .some(.none), .none: return lhs.utf8.elementsEqual(rhs.utf8)
    }
  }

  /// `sameCodeUnits`, with nil equal only to nil.
  public static func sameCodeUnits(_ lhs: String?, _ rhs: String?) -> Bool {
    guard let lhs, let rhs else { return lhs == nil && rhs == nil }

    return sameCodeUnits(lhs, rhs)
  }

  /// `Float.equals`: the same bits, with every NaN one value (`floatToIntBits`), so -0.0 differs
  /// from 0.0.
  public static func sameBitsOrBothNaN(_ lhs: Float, _ rhs: Float) -> Bool {
    lhs.bitPattern == rhs.bitPattern || (lhs.isNaN && rhs.isNaN)
  }

  /// `sameBitsOrBothNaN`, with nil equal only to nil.
  public static func sameBitsOrBothNaN(_ lhs: Float?, _ rhs: Float?) -> Bool {
    guard let lhs, let rhs else { return lhs == nil && rhs == nil }

    return sameBitsOrBothNaN(lhs, rhs)
  }

  /// `List<Float>.equals`: the same length and `sameBitsOrBothNaN` element by element.
  public static func sameBitsOrBothNaN(_ lhs: [Float], _ rhs: [Float]) -> Bool {
    lhs.count == rhs.count && zip(lhs, rhs).allSatisfy(sameBitsOrBothNaN)
  }
}
