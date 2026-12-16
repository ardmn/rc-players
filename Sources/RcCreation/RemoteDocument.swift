import RcWireOperations

#if canImport(Foundation)
  import Foundation
#endif

/// Why a document could not be encoded.
public enum RemoteEncodingError: Error, Sendable, Hashable {
  /// Two variables share `name` but not their type or default, so a host write by that name
  /// could reach only one of them.
  case conflictingVariable(name: String)
  /// An expression has more terms than a `FloatExpression` holds.
  case expressionTooLong(terms: Int, limit: Int)
  /// The display scale is not a positive, finite number.
  case invalidDisplayScale(Double)
  /// The document's size is not positive and finite, or does not fit the header.
  case invalidDocumentSize(width: Double, height: Double)
  /// A font weight outside 1...1000.
  case invalidFontWeight(Double)
  /// A flex weight that is not positive and finite.
  case invalidFlexWeight(Double)
  /// A scroll view's initial offset that is negative or not finite.
  case invalidScrollOffset(Double)
  /// A spacer's minimum length that is negative or not finite, as no `WidthIn` or `HeightIn`
  /// minimum can be.
  case invalidSpacerMinLength(Double)
  /// A scroll view's page count that is not 1 or more, or more than a touch expression's stops.
  case invalidPageCount(Int)
  /// One ``RemoteScrollPosition`` given to two scroll views: a position belongs to one.
  case scrollPositionReused
  /// A number format whose digit counts are outside 0...16.
  case invalidNumberFormat(integerDigits: Int, decimals: Int)
  /// A number is a NaN or an infinity. On the wire a NaN is a reference to a variable, so it
  /// cannot be written as a value.
  case nonFiniteValue
  /// An integer does not fit in the 32 bits the wire carries.
  case integerOutOfRange(Int)
  /// An image's pixel size is outside 1 to 65,535 on either axis.
  case invalidImageSize(width: Int, height: Int)
  /// Stack content that is neither a view nor one of this package's own types.
  case unsupportedContent(String)
  /// A canvas's size was used outside that canvas's own drawing.
  case canvasSizeOutsideCanvas
  /// A computed text setter reads a value that an earlier action of the same tap writes. The
  /// player would copy the text from before that write; write the value in a separate tap, or
  /// show the computed text directly.
  case textSetterReadsEarlierWrite
  /// Two tap modifiers of one view share a value one of them writes. Players run stacked tap
  /// modifiers in different orders, so put the actions in one modifier, in the order to run them.
  case tapModifiersShareVariable
  /// A tap reads a variable after a host action, which can write it: AndroidX calls the host in
  /// place, running a view's `onTapGesture`s in the order they are called, and the native player
  /// calls it after the tap. Put host actions after the reads, in the last `onTapGesture`.
  case variableReadAfterHostAction
  /// Text interpolates a value with no text form, named here by its type: a colour, visibility
  /// or state variable, a binding, or a Swift value other than a `BinaryInteger`,
  /// `BinaryFloatingPoint`, `Bool`, string, `Character` or `Unicode.Scalar`, such as `Decimal`.
  /// Interpolate `String(describing:)` to show a description.
  case interpolationWithoutText(String)
  /// The bindings refused an operation.
  case wire(WireError)
}

/// A Remote Compose document, composed in Swift and encoded as the `.rc` bytes any player reads.
///
/// ```swift
/// let document = RemoteDocument(width: 360, height: 200, displayScale: 2) {
///   RemoteVStack(alignment: .leading, spacing: 8) {
///     RemoteText("Hello").font(.title)
///     RemoteText(RemoteVariable("subtitle", default: "from Swift"))
///       .foregroundStyle(.secondary)
///   }
///   .padding(16)
/// }
/// let bytes = try document.encode()
/// ```
///
/// Every length is in points, as in SwiftUI. The document is written in pixels at
/// `displayScale` pixels per point, which the header records as the density it was generated at.
public struct RemoteDocument: Sendable {
  /// The width, in points.
  public let width: Double
  /// The height, in points.
  public let height: Double
  /// Pixels per point.
  public let displayScale: Double
  /// What assistive technologies read for the document as a whole.
  public let accessibilityLabel: String?
  let content: any RemoteView

  public init(
    width: Double,
    height: Double,
    displayScale: Double = 1,
    accessibilityLabel: String? = nil,
    @RemoteViewBuilder content: () -> some RemoteView
  ) {
    self.width = width
    self.height = height
    self.displayScale = displayScale
    self.accessibilityLabel = accessibilityLabel
    self.content = content()
  }

  /// The document's `.rc` bytes.
  public func encode() throws(RemoteEncodingError) -> [UInt8] {
    guard displayScale > 0, displayScale.isFinite else {
      throw RemoteEncodingError.invalidDisplayScale(displayScale)
    }
    let pixelWidth = (width * displayScale).rounded()
    let pixelHeight = (height * displayScale).rounded()
    guard pixelWidth >= 1, pixelHeight >= 1, pixelWidth <= Double(Int32.max),
      pixelHeight <= Double(Int32.max)
    else {
      throw RemoteEncodingError.invalidDocumentSize(width: width, height: height)
    }

    let writer = RemoteWriter(displayScale: Float(displayScale))
    let content = content
    try Self.onLargeStack { () throws(RemoteEncodingError) in try writer.writeRoot(content) }

    var properties = [
      WireHeaderProperty(key: HeaderProperty.docWidth, value: .int(Int32(pixelWidth))),
      WireHeaderProperty(key: HeaderProperty.docHeight, value: .int(Int32(pixelHeight))),
      WireHeaderProperty(
        key: HeaderProperty.docDensityAtGeneration, value: .float(Float(displayScale))),
    ]
    // Sizes are written in pixels, but AndroidX reads a `DimensionIn` bound as dp unless the
    // document declares pixels (`DimensionInModifierOperation.java:56` at eea249910d72).
    let writesDimensionIn = writer.body.contains { operation in
      switch operation {
      case .widthInModifierOperation, .heightInModifierOperation: true
      default: false
      }
    }
    if writesDimensionIn {
      properties.append(
        WireHeaderProperty(
          key: HeaderProperty.docDensityBehavior, value: .int(HeaderConstants.densityBehaviorPixels)
        ))
    }
    if let accessibilityLabel {
      properties.append(
        WireHeaderProperty(
          key: HeaderProperty.docContentDescription, value: .string(accessibilityLabel)))
    }
    let document = WireDocument(
      width: Int32(pixelWidth), height: Int32(pixelHeight), isModernHeader: true,
      properties: properties, operations: writer.declarations + writer.body)
    do {
      return try document.save()
    } catch {
      throw RemoteEncodingError.wire(error)
    }
  }

  #if canImport(Foundation)
    /// The document's `.rc` bytes as `Data`, for a player or a file.
    public func encodedData() throws(RemoteEncodingError) -> Data { Data(try encode()) }
  #endif

  /// The stack the writer runs on: 16 MiB.
  static let writerStackSize = 16 << 20

  /// Runs `body` on a thread with a large stack, and waits for it.
  ///
  /// The writer recurses through the view tree, a generic call or two per modifier and stack, and
  /// unoptimised builds spend a lot of stack on each. A secondary thread's 512 KiB on Apple
  /// platforms (where `encode()` may be called from a task or a test) is not enough for a modest
  /// settings screen, and overflowing it is a crash, not an error. Where Foundation is missing,
  /// `body` runs on the calling thread.
  static func onLargeStack(
    _ body: @escaping () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    #if canImport(Foundation)
      final class Outcome: @unchecked Sendable {
        var error: RemoteEncodingError?
        let done = DispatchSemaphore(value: 0)
      }
      let outcome = Outcome()
      nonisolated(unsafe) let body = body
      let thread = Thread {
        do throws(RemoteEncodingError) {
          try body()
        } catch {
          outcome.error = error
        }
        outcome.done.signal()
      }
      thread.stackSize = writerStackSize
      thread.start()
      outcome.done.wait()
      if let error = outcome.error { throw error }
    #else
      try body()
    #endif
  }
}

extension HeaderProperty {
  private static func tag(_ key: Int32, _ type: Int32) -> Int16 {
    Int16(key | type << Int32(HeaderProperty.BitLayout.tagDataTypeShift))
  }

  static func int(_ key: Int32, _ value: Int32) -> HeaderProperty {
    HeaderProperty(
      tag: tag(key, HeaderConstants.dataTypeInt), itemLen: Int16(MemoryLayout<Int32>.size),
      intValue: value)
  }

  static func float(_ key: Int32, _ value: Float) -> HeaderProperty {
    HeaderProperty(
      tag: tag(key, HeaderConstants.dataTypeFloat), itemLen: Int16(MemoryLayout<Float>.size),
      floatValue: value)
  }

  /// A string property: its length word, then its UTF-8 bytes.
  static func string(_ key: Int32, _ value: String) -> HeaderProperty {
    HeaderProperty(
      tag: tag(key, HeaderConstants.dataTypeString),
      itemLen: Int16(clamping: MemoryLayout<Int32>.size + value.utf8.count), stringValue: value)
  }
}
