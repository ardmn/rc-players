import Foundation
#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

enum NativeTextDirection {
  case leftToRight
  case rightToLeft
}

enum NativeResolvedTextAlignment: Equatable {
  case left
  case right
  case center
  case justified
}

enum NativeResolvedTextOverflow: Equatable {
  case clip
  case visible
  case tail
  case head
  case middle
}

enum NativeResolvedLineBreak: Equatable {
  case clip
  case wordWrap
  case tail
  case head
  case middle
}

enum NativeTextPolicy {
  static func alignment(
    value: NativeSwiftTextAlignment, justified: Bool, direction: NativeTextDirection
  ) -> NativeResolvedTextAlignment {
    if justified { return .justified }
    switch value {
    case .left: return .left
    case .right: return .right
    case .center: return .center
    case .end: return direction == .rightToLeft ? .left : .right
    // `justify` aligns to the start: justification is the separate `isJustified` switch.
    case .start, .justify: return direction == .rightToLeft ? .right : .left
    }
  }

  static func overflow(_ value: Int) -> NativeResolvedTextOverflow {
    switch value {
    case NativeSwiftTextOverflow.visible: return .visible
    case NativeSwiftTextOverflow.ellipsis: return .tail
    case NativeSwiftTextOverflow.startEllipsis: return .head
    case NativeSwiftTextOverflow.middleEllipsis: return .middle
    default: return .clip
    }
  }

  static func numberOfLines(overflow: Int, maximum: Int) -> Int {
    maximum > 1 && (overflow == NativeSwiftTextOverflow.clip || overflow == NativeSwiftTextOverflow.visible)
      ? 0 : max(maximum, 1)
  }

  static func lineBreak(overflow: Int) -> NativeResolvedLineBreak {
    switch self.overflow(overflow) {
    case .clip: return .clip
    case .visible: return .wordWrap
    case .tail: return .tail
    case .head: return .head
    case .middle: return .middle
    }
  }
}

/// The parts of a text snapshot the hosts lay its label out and draw it with.
struct NativeTextStyle: Equatable {
  let fontStyle: Int
  let fontFamilyID: Int
  let fontFamilyName: String?
  let alignment: NativeSwiftTextAlignment
  let overflow: Int
  let maxLines: Int
  let letterSpacing: CGFloat
  let lineHeightAdd: CGFloat
  let lineHeightMultiplier: CGFloat
  let breakStrategy: Int
  let hyphenation: Int
  let isJustified: Bool
  let isUnderlined: Bool
  let isStruckThrough: Bool
  /// Whether `CoreText` autosizes the text, which lays it out as lines.
  let isAutosized: Bool
  /// `CoreText`'s variation axes and layout features, in the one list the document wrote.
  let fontSettings: [NativeSwiftFontSetting]

  static let `default` = NativeTextStyle(
    swiftSnapshot: NativeSwiftTextSnapshot(
      value: "", colorARGB: 0xff00_0000, size: 16, style: NativeSwiftFontStyle.normal,
      weight: 400, familyID: -1, alignment: .left, overflow: NativeSwiftTextOverflow.clip,
      maximumLines: Int.max))

  init(swiftSnapshot snapshot: NativeSwiftTextSnapshot) {
    fontStyle = snapshot.style
    fontFamilyID = snapshot.familyID
    fontFamilyName = snapshot.familyName
    alignment = snapshot.alignment
    overflow = snapshot.overflow
    maxLines = snapshot.maximumLines
    letterSpacing = 0
    lineHeightAdd = 0
    lineHeightMultiplier = 1
    breakStrategy = 0
    hyphenation = 0
    isJustified = false
    isUnderlined = false
    isStruckThrough = false
    isAutosized = snapshot.autosize != nil
    fontSettings = snapshot.fontSettings
  }
}
