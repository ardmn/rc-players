/// Equality as Kotlin's `equals` decides it, for every check that must agree with the Kotlin
/// player: a host value's "no change" test, a reopen's seed check, and whether a view redraws.
public enum NativeSwiftKotlinEquality {
  /// `String.equals`: the same characters in the same encoding. Swift's `==` also equates
  /// canonically equivalent text ("é" and "e" + U+0301), so a host's rewrite of composed text to
  /// its decomposed form would be dropped as "no change".
  ///
  /// Runs on the main thread for every text a frame draws. Cost: O(1) when the UTF-8 lengths
  /// differ (a native string stores its length); otherwise one `memcmp` of the UTF-8 bytes, or a
  /// byte-by-byte walk for a bridged `NSString`. Frame text is short (a label, tens of bytes).
  public static func sameCodeUnits(_ lhs: String, _ rhs: String) -> Bool {
    guard lhs.utf8.count == rhs.utf8.count else { return false }
    let contiguous = lhs.utf8.withContiguousStorageIfAvailable { lhsBytes in
      rhs.utf8.withContiguousStorageIfAvailable { rhsBytes in
        lhsBytes.elementsEqual(rhsBytes)
      }
    }
    return contiguous.flatMap { $0 } ?? lhs.utf8.elementsEqual(rhs.utf8)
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
