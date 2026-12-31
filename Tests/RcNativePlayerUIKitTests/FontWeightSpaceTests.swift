#if canImport(AppKit) || canImport(UIKit)
  import CoreText
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  #if canImport(UIKit)
    import UIKit
    private typealias AppleFont = UIFont
  #else
    import AppKit
    private typealias AppleFont = NSFont
  #endif

  /// Apple's name for each tested CSS weight: both ends of the 1...1000 range, the named weights,
  /// the halves between them and their neighbours.
  let namedWeightsOfCSSWeights: [(css: Float, apple: SystemFontWeight)] = [
    (1, .ultraLight), (50, .ultraLight), (100, .ultraLight), (150, .thin), (200, .thin),
    (250, .light), (300, .light), (350, .regular), (400, .regular), (449, .regular),
    (450, .medium), (500, .medium), (550, .semibold), (600, .semibold), (625, .semibold),
    (649, .semibold), (650, .bold), (675, .bold), (700, .bold), (750, .heavy), (800, .heavy),
    (850, .black), (900, .black), (950, .black), (1000, .black),
  ]

  /// Apple's name for a tested CSS weight.
  private func appleWeight(_ cssWeight: Float) throws -> AppleFont.Weight {
    try #require(namedWeightsOfCSSWeights.first { $0.css == cssWeight }).apple
  }

  /// What tells one system face from another.
  private struct Face: Equatable, CustomStringConvertible {
    let pointSize: CGFloat
    let weight: Double
    let isItalic: Bool
    /// Differs between the system, serif, rounded and monospaced designs.
    let familyName: String

    var description: String {
      "\(familyName) \(pointSize) pt, weight \(weight), italic \(isItalic)"
    }

    init(pointSize: CGFloat, weight: Double, isItalic: Bool, familyName: String) {
      self.pointSize = pointSize
      self.weight = weight
      self.isItalic = isItalic
      self.familyName = familyName
    }

    init(_ font: AppleFont) throws {
      let traits = CTFontCopyTraits(font as CTFont) as NSDictionary
      let weight = try #require(traits[kCTFontWeightTrait] as? NSNumber)
      self.init(
        pointSize: font.pointSize, weight: weight.doubleValue,
        isItalic: CTFontGetSymbolicTraits(font as CTFont).contains(.traitItalic),
        familyName: CTFontCopyFamilyName(font as CTFont) as String)
    }

    #if canImport(UIKit)
      /// The face of Apple's system font of `design` at `cssWeight`, scaled for Dynamic Type as
      /// the player's label is.
      static func system(
        size: CGFloat, cssWeight: Float, italic: Bool,
        design: UIFontDescriptor.SystemDesign = .default
      ) throws -> Face {
        let system = UIFont.systemFont(ofSize: size, weight: try appleWeight(cssWeight))
        let descriptor = try #require(system.fontDescriptor.withDesign(design))
        let designed = UIFont(descriptor: descriptor, size: size)
        let upright = try Face(designed)
        return Face(
          pointSize: UIFontMetrics.default.scaledFont(for: designed).pointSize,
          weight: upright.weight, isItalic: italic, familyName: upright.familyName)
      }
    #else
      /// The face of Apple's system font of `size` at `cssWeight`.
      static func system(size: CGFloat, cssWeight: Float, italic: Bool) throws -> Face {
        let upright = try Face(
          AppleFont.systemFont(ofSize: size, weight: try appleWeight(cssWeight)))
        return Face(
          pointSize: size, weight: upright.weight, isItalic: italic, familyName: upright.familyName)
      }
    #endif
  }

  private let testedWeights = namedWeightsOfCSSWeights.map(\.css)

  /// The point sizes of Apple's caption, body and large title text styles.
  private let captionSize: Float = 11
  private let bodySize: Float = 17
  private let largeTitleSize: Float = 34

  /// The weights a change in place goes from and to.
  private let regularWeight: Float = 400
  private let semiboldWeight: Float = 600

  /// A size and slant every weight is drawn in.
  struct FontWeightTextStyle: Sendable, CustomTestStringConvertible {
    let size: Float
    let italic: Bool

    var testDescription: String { "\(size) pt\(italic ? " italic" : "")" }

    static let all = [captionSize, bodySize, largeTitleSize].flatMap { size in
      [false, true].map { FontWeightTextStyle(size: size, italic: $0) }
    }
  }

  /// Documents of one-line texts, one per weight, each in its own box that hugs it.
  private enum WeightDocument {
    static let sample = "Hamburgefonstiv 0123456789"
    /// Large enough that no text is wrapped or squeezed, so one document point is one view point.
    static let side = 2_000
    private static let stringID = 60
    private static let weightID = 61
    static let weightName = "weight"
    private static let columnID = 30
    private static let columnContentID = 31
    private static let noAnimation = -1
    private static let noFamily = -1
    private static let familyID = 62
    private static let playerWidthID = 63
    private static let oneLine = 1

    private static let firstTextID = 100
    private static let firstBoxID = 200
    private static let firstBoxContentID = 300

    static func textID(_ index: Int) -> Int { firstTextID + index }
    static func boxID(_ index: Int) -> Int { firstBoxID + index }
    private static func boxContentID(_ index: Int) -> Int { firstBoxContentID + index }

    /// - Parameter family: the font family every text names, or nil to name none.
    static func data(weights: [Float], style: FontWeightTextStyle, family: String? = nil) -> Data {
      let words = weights.map { Int(Int32(bitPattern: $0.bitPattern)) }
      return document(style: style, weightWords: words, family: family)
    }

    /// One text whose weight is the float a host names `weightName`, `initial` until then.
    static func data(namedWeight initial: Float, style: FontWeightTextStyle) -> Data {
      document(style: style, weightWords: [NativeTestWire.reference(weightID)]) { wire in
        wire.u8(NativeSwiftWireOpcode.dataFloat).int(weightID).float(initial)
        wire.named(weightID, NativeTestWire.NamedType.float, weightName)
      }
    }

    /// One text whose weight is the player's width.
    static func dataWithPlayerWidthAsWeight(style: FontWeightTextStyle) -> Data {
      document(style: style, weightWords: [NativeTestWire.reference(playerWidthID)]) { wire in
        wire.u8(NativeSwiftWireOpcode.componentValue)
          .int(NativeTestWire.ComponentValueType.width).int(NativeTestWire.rootComponentID)
          .int(playerWidthID)
      }
    }

    private static func document(
      style: FontWeightTextStyle, weightWords: [Int], family: String? = nil,
      variables: (NativeTestWire) -> Void = { _ in }
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let slant = style.italic ? NativeSwiftFontStyle.italic : NativeSwiftFontStyle.normal
      let wire = NativeTestWire()
      wire.header(width: side, height: side)
      wire.u8(Op.dataText).int(stringID).utf8(sample)
      if let family { wire.u8(Op.dataText).int(familyID).utf8(family) }
      variables(wire)
      wire.u8(Op.layoutRoot).int(NativeTestWire.rootComponentID)
      wire.u8(Op.layoutColumn).int(columnID).int(noAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.layoutContent).int(columnContentID)
      for (index, weightWord) in weightWords.enumerated() {
        wire.u8(Op.layoutBox).int(boxID(index)).int(noAnimation)
          .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
        wire.u8(Op.layoutContent).int(boxContentID(index))
        wire.u8(Op.layoutText).int(textID(index)).int(noAnimation).int(stringID)
          .int(NativeTestDocuments.opaqueBlack).float(style.size).int(slant).int(weightWord)
          .int(family == nil ? noFamily : familyID).int(NativeSwiftTextAlignment.left.rawValue)
          .int(NativeSwiftTextOverflow.clip).int(oneLine)
        // Closes the text, the box's content and the box.
        for _ in 0..<3 { wire.u8(Op.containerEnd) }
      }
      // Closes the column's content, the column and the root.
      for _ in 0..<3 { wire.u8(Op.containerEnd) }
      return wire.data
    }
  }

  #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @MainActor @Suite struct FontWeightSpaceTests {
      /// Layout rounds a text's width up to a whole point.
      private static let widthTolerance: CGFloat = 1

      private func player(_ data: Data) throws -> NSView {
        let view = try NativeAppKitWindowController.makeView(data: data)
        view.frame = NSRect(x: 0, y: 0, width: WeightDocument.side, height: WeightDocument.side)
        view.layoutSubtreeIfNeeded()
        return view
      }

      private func label(at index: Int, in view: NSView) throws -> NSTextField {
        let component = try #require(view.componentView(withID: WeightDocument.textID(index)))
        return try #require(component.subviews.lazy.compactMap { $0 as? NSTextField }.first)
      }

      private func drawnFace(at index: Int, in view: NSView) throws -> Face {
        try Face(try #require(label(at: index, in: view).font))
      }

      @Test(arguments: FontWeightTextStyle.all)
      func aTextIsDrawnInApplesSystemFontOfItsWeight(style: FontWeightTextStyle) throws {
        let view = try player(WeightDocument.data(weights: testedWeights, style: style))

        for (index, weight) in testedWeights.enumerated() {
          let expected = try Face.system(
            size: CGFloat(style.size), cssWeight: weight, italic: style.italic)
          let drawn = try drawnFace(at: index, in: view)
          #expect(drawn == expected, "weight \(weight)")
        }
      }

      @Test(arguments: FontWeightTextStyle.all)
      func aBoxHugsItsTextAsWideAsApplesFontOfThatWeight(style: FontWeightTextStyle) throws {
        // The box only aligns, so it has no view: the tree tells how wide it is.
        let tree = try NativeAppKitWindowController.renderFrame(
          data: WeightDocument.data(weights: testedWeights, style: style), executionLimits: .init()
        ).tree

        for (index, weight) in testedWeights.enumerated() {
          let upright = NSFont.systemFont(
            ofSize: CGFloat(style.size), weight: try appleWeight(weight))
          let font =
            style.italic
            ? NSFontManager.shared.convert(upright, toHaveTrait: .italicFontMask) : upright
          let expected = (WeightDocument.sample as NSString).size(withAttributes: [.font: font])
          let box = try #require(tree.first { $0["id"] as? Int == WeightDocument.boxID(index) })
          let boxWidth = try #require(box["width"] as? Double)
          #expect(
            abs(boxWidth - expected.width) <= Self.widthTolerance,
            "weight \(weight): box \(boxWidth), Apple's text \(expected.width)")
        }
      }

      /// The AppKit player takes no host writes, so the document's weight follows its width.
      @Test func aWeightThatChangesInsideTheDocumentChangesTheSameLabelsFont() throws {
        let style = FontWeightTextStyle(size: bodySize, italic: false)
        let view = try NativeAppKitWindowController.makeView(
          data: WeightDocument.dataWithPlayerWidthAsWeight(style: style))
        layOut(view, width: CGFloat(regularWeight))
        let shown = try label(at: 0, in: view)
        try #require(
          try drawnFace(at: 0, in: view)
            == Face.system(size: CGFloat(style.size), cssWeight: regularWeight, italic: false)
        )

        layOut(view, width: CGFloat(semiboldWeight))

        let expected = try Face.system(
          size: CGFloat(style.size), cssWeight: semiboldWeight, italic: false)
        #expect(try label(at: 0, in: view) === shown)
        #expect(try drawnFace(at: 0, in: view) == expected)
      }

      /// Lays the player out at `width`, then once more for the pass that reads that width.
      private func layOut(_ view: NSView, width: CGFloat) {
        view.frame = NSRect(x: 0, y: 0, width: width, height: CGFloat(WeightDocument.side))
        for _ in 0..<2 {
          view.needsLayout = true
          view.layoutSubtreeIfNeeded()
        }
      }
    }
  #endif

  #if canImport(UIKit)
    /// A font family as a document names it, and the system design Apple draws it with.
    struct FontWeightFamily: Sendable, CustomTestStringConvertible {
      let name: String?
      let design: UIFontDescriptor.SystemDesign

      var testDescription: String { name ?? "no family" }
      /// SF Rounded ships no italic face, so its italic text stays upright.
      var hasItalicFace: Bool { design != .rounded }
      /// UIKit gives the regular face for these designs' medium italic when the italic trait is
      /// applied after the design.
      var losesMediumWeightWhenSlanted: Bool { design == .serif || design == .monospaced }

      static let all = [
        FontWeightFamily(name: nil, design: .default),
        FontWeightFamily(name: "serif", design: .serif),
        FontWeightFamily(name: "apple:rounded", design: .rounded),
        FontWeightFamily(name: "monospace", design: .monospaced),
      ]
    }

    private let namedCSSWeights: [Float] = [100, 200, 300, 400, 500, 600, 700, 800, 900]
    private let halvesBetweenNames: [Float] = [450, 550, 750, 850]

    @MainActor @Suite(.serialized) struct FontWeightSpaceTests {
      /// Layout rounds a text's width up to a whole point.
      private static let widthTolerance: CGFloat = 1

      private func openedPlayer(_ data: Data) async throws -> RemoteComposeNativePlayerView {
        let view = RemoteComposeNativePlayerView(
          data: data, resourceResolver: nil, onError: { Issue.record("\($0)") })
        view.frame = CGRect(x: 0, y: 0, width: WeightDocument.side, height: WeightDocument.side)
        try await waitUntil("the document opens", within: 120) {
          !view.isOpeningDocument && !view.isBusy
        }
        view.layoutIfNeeded()
        return view
      }

      private func viewAndDescendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { viewAndDescendants(of: $0) }
      }

      private func drawnFace(in view: UIView) throws -> Face {
        let label = viewAndDescendants(of: view).lazy.compactMap { $0 as? UILabel }
          .first { $0.text == WeightDocument.sample }
        return try Face(try #require(label, "no label shows the text").font)
      }

      @Test(arguments: FontWeightTextStyle.all)
      func aTextIsDrawnInApplesSystemFontOfItsWeight(style: FontWeightTextStyle) async throws {
        for weight in testedWeights {
          let view = try await openedPlayer(
            WeightDocument.data(weights: [weight], style: style))

          let expected = try Face.system(
            size: CGFloat(style.size), cssWeight: weight, italic: style.italic)
          let drawn = try drawnFace(in: view)
          #expect(drawn == expected, "weight \(weight)")
        }
      }

      @Test(arguments: FontWeightFamily.all, [false, true])
      func aFamilyKeepsItsDesignAtEveryWeight(family: FontWeightFamily, italic: Bool) async throws {
        let style = FontWeightTextStyle(size: bodySize, italic: italic)

        for weight in namedCSSWeights + halvesBetweenNames {
          let view = try await openedPlayer(
            WeightDocument.data(weights: [weight], style: style, family: family.name))

          let expected = try Face.system(
            size: CGFloat(style.size), cssWeight: weight, italic: italic && family.hasItalicFace,
            design: family.design)
          let drawn = try drawnFace(in: view)
          let isMedium = try appleWeight(weight) == .medium
          #expect(drawn.pointSize == expected.pointSize, "weight \(weight)")
          #expect(drawn.isItalic == expected.isItalic, "weight \(weight)")
          #expect(drawn.familyName == expected.familyName, "weight \(weight)")
          withKnownIssue("A medium italic is drawn regular") {
            #expect(drawn.weight == expected.weight, "weight \(weight)")
          } when: {
            italic && isMedium && family.losesMediumWeightWhenSlanted
          }
        }
      }

      @Test func aHostThatChangesOnlyTheWeightChangesTheLabelsFontAndItsBoxsWidth() async throws {
        let style = FontWeightTextStyle(size: bodySize, italic: false)
        let view = try await openedPlayer(
          WeightDocument.data(namedWeight: regularWeight, style: style))

        #expect(
          await view.submit(.float(semiboldWeight), for: WeightDocument.weightName) == .accepted
        )
        try await waitUntil("the write is drawn", within: 120) { !view.isBusy }
        view.layoutIfNeeded()

        let expected = try Face.system(
          size: CGFloat(style.size), cssWeight: semiboldWeight, italic: false)
        #expect(try drawnFace(in: view) == expected)

        let font = UIFontMetrics.default.scaledFont(
          for: .systemFont(
            ofSize: CGFloat(style.size), weight: try appleWeight(semiboldWeight)))
        // The document's letter spacing is zero, which the player states as an explicit kern.
        let textWidth = (WeightDocument.sample as NSString)
          .size(withAttributes: [.font: font, .kern: 0]).width
        let identifier = nativeComponentAccessibilityIdentifier(
          componentID: WeightDocument.boxID(0))
        let box = try #require(
          viewAndDescendants(of: view).first { $0.accessibilityIdentifier == identifier })
        #expect(
          abs(box.frame.width - textWidth) <= Self.widthTolerance,
          "box \(box.frame.width), Apple's text \(textWidth)")
      }
    }
  #endif
#endif
