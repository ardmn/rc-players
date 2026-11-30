import Foundation

/// How a session reads a float a host may have made NaN or infinite, and which ids a document
/// computes, as AndroidX's `RemoteComposeState` and the Kotlin player treat host values.
extension NativeSwiftDocumentSession {
  /// The longest text a `TextMerge` may produce, in UTF-16 units (`MAX_TEXT_LENGTH`,
  /// TextMerge.java:41); Kotlin's `RcTextMerge.MAX_LENGTH`.
  static let maximumTextMergeLength = 16 * 1024

  /// A `widthIn` / `heightIn` maximum above this is no bound, as the wire's -1 is: far past any
  /// screen, so a saturated infinity lands here.
  static let maximumReadAsUnbounded: Float = 1_000_000

  /// A layout or text field's float: NaN reads 0 and an infinity saturates, as truncation toward
  /// zero and Kotlin's `roundHalfUpToInt` read it.
  static func resolvedFloat(_ word: UInt32, values: [Int: Float]) -> Float {
    nativeSwiftSaturated(NativeSwiftFloatExpression.resolve(word, values: values))
  }

  /// A `widthIn` / `heightIn` maximum: NaN is no bound (`noMaximum`), as the Kotlin player's
  /// `applyWidthRange` passes `Dp.Unspecified`, and so is one above `maximumReadAsUnbounded`.
  static func resolvedMaximum(_ word: UInt32, values: [Int: Float]) -> Float {
    let resolved = NativeSwiftFloatExpression.resolve(word, values: values)
    let saturated = nativeSwiftSaturated(resolved)
    let isUnbounded = resolved.isNaN || saturated > maximumReadAsUnbounded
    return isUnbounded ? NativeSwiftNodeSnapshot.noMaximum : saturated
  }

  /// Every id a document operation computes a float for, so a host write equal to its value leaves
  /// it computed. O(the document's operations), once per open.
  static func computedFloatIDs(of document: ParsedDocument) -> Set<Int> {
    var computedIDs = Set(document.expressions.map(\.id))
    computedIDs.formUnion(document.textLengths.map(\.outputID))
    computedIDs.formUnion(document.timeAttributes.map(\.outputID))
    computedIDs.formUnion(document.colorAttributes.map(\.outputID))
    computedIDs.formUnion(document.componentValues.map(\.valueID))
    computedIDs.formUnion(document.idLookups.map(\.outputID))
    computedIDs.formUnion(document.dataMapLookups.map(\.outputID))
    computedIDs.formUnion(document.integerExpressionOrder)
    for operation in document.matrixVectorMath { computedIDs.formUnion(operation.outputIDs) }
    return computedIDs
  }
}
