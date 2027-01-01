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

      #expect(try player.picture().inkBands == text.linesOfThreeWords)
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
        let (drawn, expected) = try (player.picture(), newPlayer.picture())
        #expect(try player.componentSize() == newPlayer.componentSize(), "fixed: \(hasFixedSize)")
        #expect(expected.inkBands > 0)
        #expect(drawn.inkBands == expected.inkBands, "first frame, fixed: \(hasFixedSize)")
        newPlayer.layOutAgain()
        let expectedLater = try newPlayer.picture()
        // A failed `==` in `#expect` would print every pixel.
        let isLaterFrame = drawn == expectedLater
        expectFirstFrame(of: text, isDrawn: drawn == expected)
        #expect(isLaterFrame, "not a later frame, fixed: \(hasFixedSize)")
      }
    }

    @Test(arguments: ChangedText.all)
    func aRepeatedLayoutDrawsTheSame(text: ChangedText) throws {
      for hasFixedSize in [false, true] {
        var text = text
        (text.hasFixedSize, text.words) = (hasFixedSize, ChangedText.threeWords)
        let player = try ChangedTextPlayer(text)
        let firstFrame = try player.picture()

        player.layOutAgain()

        expectFirstFrame(of: text, isDrawn: try player.picture() == firstFrame)
      }
    }

    private func expectFirstFrame(
      of text: ChangedText, isDrawn: Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) {
      withKnownIssue("the first layout of Apple's UIKit leaves the dots out") {
        #expect(isDrawn, "fixed: \(text.hasFixedSize)", sourceLocation: sourceLocation)
      } when: {
        text.getsItsDotsLater && Self.isInAppleUIKit
      }
    }

    /// `scripts/ios-linux/run.sh` sets it for the UIKit that runs these tests on Linux.
    private static let isInAppleUIKit =
      ProcessInfo.processInfo.environment["APKSIM_STATE"] == nil
  }

  enum TextChange: CaseIterable {
    case longer, shorterAgain, sameWords, largerLetters

    /// What the document opens with, then what each later frame shows.
    var frames: [(words: String, fontSize: Float)] {
      typealias Text = ChangedText
      return switch self {
      case .longer: [(Text.oneWord, Text.fontSize), (Text.threeWords, Text.fontSize)]
      case .shorterAgain: TextChange.longer.frames + [(Text.oneWord, Text.fontSize)]
      case .sameWords: [(Text.threeWords, Text.fontSize), (Text.threeWords, Text.fontSize)]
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
    /// As much larger as the letters in the text size of the device.
    static let room = CGSize(width: scaledLetters(roomWidth), height: scaledLetters(roomHeight))
    private static let (roomWidth, roomHeight): (CGFloat, CGFloat) = (100, 140)  // lint-ok: R13 named
    private static func scaledLetters(_ size: CGFloat) -> CGFloat {
      UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: size)).pointSize.rounded()
    }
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

    /// One line is never broken (TextLayout.java:560). Of two, dots at the end keep the limit and
    /// clip and visible have all lines (StaticLayout.java:972-977, 1085). Nil for dots at the start
    /// or in the middle, which Android has for one line only (CoreText.java:905-907).
    var linesOfThreeWords: Int? {
      switch overflow {
      case Overflow.ellipsis: min(maximumLines, 3)
      case Overflow.clip, Overflow.visible: maximumLines == 1 ? 1 : 3
      default: maximumLines == 2 ? nil : min(maximumLines, 3)
      }
    }

    /// Lines over the limit get their dots in the second layout of a box of a fixed size.
    var getsItsDotsLater: Bool {
      measureVersion == NativeSwiftMeasureVersion.compositional && hasFixedSize
        && maximumLines == 2 && words == Self.threeWords
        && ![Overflow.clip, Overflow.visible].contains(overflow)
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
      layOut()
      // A label keeps what it drew.
      _ = try picture()
    }

    func show(words: String, fontSize: Float = ChangedText.fontSize) throws {
      try #require(session.setString(words, for: ChangedText.wordsName))
      try #require(session.setFloat(fontSize, for: ChangedText.fontSizeName))
      try #require(view.update(node: Self.node(of: session), images: [:], fontNames: [:]))
      layOut()
    }

    func layOutAgain() {
      for component in view.selfAndDescendants { component.setNeedsLayout() }
      layOut()
    }

    func componentSize() throws -> CGSize {
      let label = view.selfAndDescendants.lazy.compactMap { $0 as? NativeTextLabel }.first
      return try #require(label?.superview).bounds.size
    }

    func picture() throws -> ChangedTextPicture { try ChangedTextPicture(of: view) }

    private static func node(of session: NativeSwiftDocumentSession) throws -> NativeNode {
      let snapshot = try session.snapshot(timeSeconds: 1)
      return NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior)
    }

    private func layOut() {
      for component in view.selfAndDescendants { component.layoutIfNeeded() }
    }
  }

  /// The grey of each pixel, one byte each, on white paper.
  private struct ChangedTextPicture: Equatable {
    private let rows: [[UInt8]]

    @MainActor init(of view: UIView) throws {
      let scale = view.traitCollection.displayScale
      let (width, height) = (Int(view.bounds.width * scale), Int(view.bounds.height * scale))
      var greys = [UInt8](repeating: .max, count: width * height)
      try greys.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: width, height: height,
            bitsPerComponent: UInt8.bitWidth, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        // UIKit counts from the top.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        view.layer.render(in: context)
      }
      rows = stride(from: 0, to: greys.count, by: width).map { Array(greys[$0..<$0 + width]) }
    }

    /// The runs of rows with ink, as RcPlayerTextMeasurementTest.kt:229-245 counts lines.
    var inkBands: Int {
      let leastInk: UInt8 = 100
      let hasInk = rows.map { $0.contains { $0 < leastInk } }
      return zip([false] + hasInk, hasInk).filter { !$0 && $1 }.count
    }
  }
#endif
