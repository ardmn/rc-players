#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  // AndroidX 81a15b38f0c7 measures a changed text anew (TextLayout.java:182-219, 523-524, 560-588).
  // Cells: TextLayout, CoreText x measure version 4, 5 x each overflow x no limit, 1 and 2 lines
  // x each `TextChange`, in a box as large as the text and in one of a fixed size.

  /// A text has all its lines after a change, whatever its overflow.
  @MainActor @Suite(.serialized) struct NativeChangedTextLinesTests {
    @Test(arguments: ChangedText.all.filter { $0.linesOfThreeWords != nil })
    func aLongerTextHasTheLinesOfAndroidX(text: ChangedText) throws {
      var text = text
      text.hasFixedSize = true
      let player = try ChangedTextPlayer(text)

      try player.show(words: ChangedText.threeWords)

      let endOfTheLetters = try player.picture().frameOfInk(ofAtLeast: 1).maxY
      let lines = endOfTheLetters / UIFont.systemFont(ofSize: CGFloat(text.fontSize)).lineHeight
      #expect(Int(lines.rounded(.up)) == text.linesOfThreeWords)
    }

    @Test(arguments: ChangedText.all, TextChange.allCases)
    func aChangedTextIsDrawnAsByANewPlayer(text: ChangedText, change: TextChange) throws {
      for hasFixedSize in [false, true] {
        var text = text
        text.hasFixedSize = hasFixedSize
        text.words = change.frames[0].words
        let player = try ChangedTextPlayer(text)

        for (words, fontSize) in change.frames.dropFirst() {
          (text.words, text.fontSize) = (words, fontSize)
          try player.show(words: words, fontSize: fontSize)
        }

        let newPlayer = try ChangedTextPlayer(text)
        #expect(try player.componentSize() == newPlayer.componentSize(), "fixed: \(hasFixedSize)")
        // A failed `==` in `#expect` would print every pixel.
        let isSamePicture = try player.picture() == newPlayer.picture()
        #expect(isSamePicture, "drawn otherwise, fixed: \(hasFixedSize)")
      }
    }
  }

  enum TextChange: CaseIterable {
    case longer, shorterAgain, sameWords, largerLetters

    /// What the document opens with, then what each later frame shows.
    var frames: [(words: String, fontSize: Float)] {
      typealias Text = ChangedText
      return switch self {
      case .longer: [(Text.oneWord, Text.fontSize), (Text.threeWords, Text.fontSize)]
      case .shorterAgain: TextChange.longer.frames + [(Text.oneWord, Text.fontSize)]
      case .sameWords: TextChange.longer.frames.suffix(1) + TextChange.longer.frames.suffix(1)
      case .largerLetters:
        [(Text.twoShortWords, Text.fontSize), (Text.twoShortWords, Text.largeFontSize)]
      }
    }
  }

  /// A text in a room with a width for one of `threeWords` on a line, and for both short words
  /// until their letters are large.
  struct ChangedText: CustomTestStringConvertible {
    static let (oneWord, twoShortWords, threeWords) = ("HOH", "HO HO", "HOHOHO HOHOHO HOHOHO")
    static let (fontSize, largeFontSize): (Float, Float) = (16, 40)  // lint-ok: R13 named
    static let room = CGSize(width: 100, height: 140)
    static let (wordsName, fontSizeName) = ("words", "letters")
    private static let (noLimit, noFamily) = (Int(Int32.max), -1)
    private static let side = NativeSwiftTextAlignment.start.rawValue
    private static let (textID, wordsID, fontSizeID) = (20, 60, 61)  // lint-ok: R13 ids
    /// `RcProfiles.PROFILE_ANDROIDX`, without which AndroidX refuses `CoreText`.
    private static let androidXProfile = 0x200
    private typealias Overflow = NativeSwiftTextOverflow
    private typealias Op = NativeSwiftWireOpcode
    private static let overflows = [
      Overflow.clip, Overflow.visible, Overflow.ellipsis, Overflow.startEllipsis,
      Overflow.middleEllipsis,
    ]

    static let all = [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ].flatMap { measureVersion in
      overflows.flatMap { overflow in
        [(false, noLimit), (false, 1), (false, 2), (true, noLimit), (true, 1), (true, 2)].map {
          ChangedText(
            isCoreText: $0, measureVersion: measureVersion, overflow: overflow, maximumLines: $1)
        }
      }
    }

    let isCoreText: Bool
    let measureVersion: Int
    let overflow: Int
    let maximumLines: Int
    var words = oneWord
    var fontSize = Self.fontSize
    var hasFixedSize = false

    /// One line is never broken (TextLayout.java:560). Nil for a limit of two without dots at the
    /// end, which AndroidX does not keep (CoreText.java:905-907) and this player does.
    var linesOfThreeWords: Int? {
      maximumLines == 2 && overflow != Overflow.ellipsis ? nil : min(maximumLines, 3)
    }

    var testDescription: String {
      "core \(isCoreText), version \(measureVersion), overflow \(overflow), limit \(maximumLines)"
    }

    var encoded: Data {
      let wire = NativeTestWire()
      typealias Key = NativeSwiftHeaderKey
      let properties = [
        (Key.documentWidth, Int(Self.room.width)), (Key.documentHeight, Int(Self.room.height)),
        (Key.profiles, Self.androidXProfile), (Key.featureMeasureVersion, measureVersion),
      ]
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(1).int(0).int(properties.count)
      for (key, setting) in properties {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(setting)
      }
      wire.u8(Op.dataText).int(Self.wordsID).utf8(words)
        .named(Self.wordsID, NativeTestWire.NamedType.string, Self.wordsName)
      wire.u8(Op.dataFloat).int(Self.fontSizeID).float(fontSize)
        .named(Self.fontSizeID, NativeTestWire.NamedType.float, Self.fontSizeName)
      wire.beginRoot()
      writeText(in: wire)
      let sides = [(Op.modifierWidth, Self.room.width), (Op.modifierHeight, Self.room.height)]
      for (opcode, side) in sides where hasFixedSize {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(side))
      }
      wire.end(2)
      return wire.data
    }

    private func writeText(in wire: NativeTestWire) {
      let fontSizeReference = NativeTestWire.reference(Self.fontSizeID)
      guard isCoreText else {
        wire.u8(Op.layoutText).declare(Self.textID).int(NativeTestWire.noAnimationID)
          .int(Self.wordsID).int(WireColor.opaqueBlack.wireWord).int(fontSizeReference)
          .int(NativeSwiftFontStyle.normal).float(NativeSwiftTextSnapshot.normalWeight)
        for setting in [Self.noFamily, Self.side, overflow, maximumLines] { wire.int(setting) }
        return
      }
      typealias Property = NativeSwiftTextProperty
      let fields = [
        (Property.componentID, Self.textID), (Property.fontSize, fontSizeReference),
        (Property.textAlign, Self.side), (Property.overflow, overflow),
        (Property.maxLines, maximumLines),
      ]
      wire.u8(Op.coreText).int(Self.wordsID).u16(fields.count)
      for (field, setting) in fields { wire.u8(field).int(setting) }
    }
  }

  /// A `ChangedText` in the UIKit component views.
  @MainActor private final class ChangedTextPlayer {
    private let session: NativeSwiftDocumentSession
    private let view: NativeComponentView

    init(_ text: ChangedText) throws {
      session = try NativeSwiftDocumentSession.open(data: text.encoded)
      view = NativeComponentView(
        node: try Self.node(of: session), images: [:], fontNames: [:],
        offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(origin: .zero, size: ChangedText.room)
      // A label shows its dots from its second layout on, and keeps what it drew.
      for _ in 0..<2 {
        for component in view.selfAndDescendants { component.setNeedsLayout() }
        for component in view.selfAndDescendants { component.layoutIfNeeded() }
      }
      _ = try picture()
    }

    func show(words: String, fontSize: Float = ChangedText.fontSize) throws {
      try #require(session.setString(words, for: ChangedText.wordsName))
      try #require(session.setFloat(fontSize, for: ChangedText.fontSizeName))
      try #require(view.update(node: Self.node(of: session), images: [:], fontNames: [:]))
      for component in view.selfAndDescendants { component.layoutIfNeeded() }
    }

    private static func node(of session: NativeSwiftDocumentSession) throws -> NativeNode {
      let snapshot = try session.snapshot(timeSeconds: 1)
      return NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior)
    }

    func componentSize() throws -> CGSize {
      let label = view.selfAndDescendants.lazy.compactMap { $0 as? NativeTextLabel }.first
      return try #require(label?.superview).bounds.size
    }

    func picture() throws -> DrawnPicture { try DrawnPicture(of: view, in: view.bounds) }
  }
#endif
