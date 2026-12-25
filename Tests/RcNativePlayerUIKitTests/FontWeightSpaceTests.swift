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

  /// Apple's weight for each CSS weight the document can name.
  private let namedWeights: [(css: Float, apple: AppleFont.Weight)] = [
    (100, .ultraLight), (200, .thin), (300, .light), (400, .regular), (500, .medium),
    (600, .semibold), (700, .bold), (800, .heavy), (900, .black),
  ]

  /// Every named weight, the midpoints between them, and the ends of the 1...1000 range.
  private let allWeights: [Float] = [
    1, 50, 100, 150, 200, 250, 300, 350, 400, 450, 500, 550, 600, 650, 700, 750, 800, 850, 900,
    950, 1000,
  ]

  /// Apple's weight for `cssWeight`: linear between two named raw values, held at the ends.
  private func appleWeight(_ cssWeight: Float) -> AppleFont.Weight {
    let lightest = namedWeights[0]
    let heaviest = namedWeights[namedWeights.count - 1]
    if cssWeight <= lightest.css { return lightest.apple }
    for (lower, upper) in zip(namedWeights, namedWeights.dropFirst()) where cssWeight <= upper.css {
      let fraction = CGFloat((cssWeight - lower.css) / (upper.css - lower.css))
      let span = upper.apple.rawValue - lower.apple.rawValue
      return AppleFont.Weight(rawValue: lower.apple.rawValue + span * fraction)
    }
    return heaviest.apple
  }

  /// What tells one system face from another.
  private struct Face: Equatable, CustomStringConvertible {
    let pointSize: CGFloat
    let weight: Double
    let isItalic: Bool

    var description: String { "\(pointSize) pt, weight \(weight), italic \(isItalic)" }

    init(pointSize: CGFloat, weight: Double, isItalic: Bool) {
      self.pointSize = pointSize
      self.weight = weight
      self.isItalic = isItalic
    }

    init(_ font: AppleFont) throws {
      let traits = CTFontCopyTraits(font as CTFont) as NSDictionary
      let weight = try #require(traits[kCTFontWeightTrait] as? NSNumber)
      self.init(
        pointSize: font.pointSize, weight: weight.doubleValue,
        isItalic: CTFontGetSymbolicTraits(font as CTFont).contains(.traitItalic))
    }

    /// The face of Apple's system font of `size` at `cssWeight`.
    static func system(size: CGFloat, cssWeight: Float, italic: Bool) throws -> Face {
      let upright = try Face(AppleFont.systemFont(ofSize: size, weight: appleWeight(cssWeight)))
      return Face(pointSize: size, weight: upright.weight, isItalic: italic)
    }
  }

  /// A size and slant every weight is drawn in.
  struct FontWeightTextStyle: Sendable, CustomTestStringConvertible {
    let size: Float
    let italic: Bool

    var testDescription: String { "\(size) pt\(italic ? " italic" : "")" }

    static let all = [Float(11), 17, 34].flatMap { size in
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
    private static let oneLine = 1

    static func textID(_ index: Int) -> Int { 100 + index }
    static func boxID(_ index: Int) -> Int { 200 + index }
    private static func boxContentID(_ index: Int) -> Int { 300 + index }

    static func data(weights: [Float], style: FontWeightTextStyle) -> Data {
      document(style: style, weightWords: weights.map { Int(Int32(bitPattern: $0.bitPattern)) })
    }

    /// One text whose weight is the float a host names `weightName`, `initial` until then.
    static func data(namedWeight initial: Float, style: FontWeightTextStyle) -> Data {
      document(style: style, weightWords: [NativeTestWire.reference(weightID)]) { wire in
        wire.u8(NativeSwiftWireOpcode.dataFloat).int(weightID).float(initial)
        wire.named(weightID, NativeTestWire.NamedType.float, weightName)
      }
    }

    private static func document(
      style: FontWeightTextStyle, weightWords: [Int], variables: (NativeTestWire) -> Void = { _ in }
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let slant = style.italic ? NativeSwiftFontStyle.italic : NativeSwiftFontStyle.normal
      let wire = NativeTestWire()
      wire.header(width: side, height: side)
      wire.u8(Op.dataText).int(stringID).utf8(sample)
      variables(wire)
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutColumn).int(columnID).int(noAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.layoutContent).int(columnContentID)
      for (index, weightWord) in weightWords.enumerated() {
        wire.u8(Op.layoutBox).int(boxID(index)).int(noAnimation)
          .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
        wire.u8(Op.layoutContent).int(boxContentID(index))
        wire.u8(Op.layoutText).int(textID(index)).int(noAnimation).int(stringID)
          .int(NativeTestDocuments.opaqueBlack).float(style.size).int(slant).int(weightWord)
          .int(noFamily).int(NativeSwiftTextAlignment.left.rawValue)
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
        let view = try player(WeightDocument.data(weights: allWeights, style: style))

        for (index, weight) in allWeights.enumerated() {
          let expected = try Face.system(
            size: CGFloat(style.size), cssWeight: weight, italic: style.italic)
          let drawn = try drawnFace(at: index, in: view)
          #expect(drawn == expected, "weight \(weight)")
        }
      }

      @Test(arguments: FontWeightTextStyle.all)
      func aBoxHugsItsTextAsWideAsApplesFontOfThatWeight(style: FontWeightTextStyle) throws {
        let view = try player(WeightDocument.data(weights: allWeights, style: style))

        for (index, weight) in allWeights.enumerated() {
          let upright = NSFont.systemFont(ofSize: CGFloat(style.size), weight: appleWeight(weight))
          let font =
            style.italic
            ? NSFontManager.shared.convert(upright, toHaveTrait: .italicFontMask) : upright
          let expected = (WeightDocument.sample as NSString).size(withAttributes: [.font: font])
          let box = try #require(view.componentView(withID: WeightDocument.boxID(index)))
          #expect(
            abs(box.frame.width - expected.width) <= Self.widthTolerance,
            "weight \(weight): box \(box.frame.width), Apple's text \(expected.width)")
        }
      }

      @Test func aSecondDocumentThatChangesOnlyTheWeightChangesTheLabelsFont() throws {
        let style = FontWeightTextStyle(size: 17, italic: false)
        let (before, after): (Float, Float) = (400, 600)
        let adapter = RemoteComposeNativePlayerRepresentable(
          data: WeightDocument.data(weights: [before], style: style), executionLimits: .init())
        let host = NativeMacRepresentableHost()
        host.frame = NSRect(x: 0, y: 0, width: WeightDocument.side, height: WeightDocument.side)
        host.load(
          data: adapter.data, policy: adapter.compatibilityPolicy,
          executionLimits: adapter.executionLimits)
        host.layoutSubtreeIfNeeded()
        try #require(
          try drawnFace(at: 0, in: host)
            == Face.system(size: CGFloat(style.size), cssWeight: before, italic: false))

        host.load(
          data: WeightDocument.data(weights: [after], style: style),
          policy: adapter.compatibilityPolicy, executionLimits: adapter.executionLimits)
        host.layoutSubtreeIfNeeded()

        let expected = try Face.system(size: CGFloat(style.size), cssWeight: after, italic: false)
        #expect(try drawnFace(at: 0, in: host) == expected)
      }
    }
  #endif

  #if canImport(UIKit)
    @MainActor @Suite(.serialized) struct FontWeightSpaceTests {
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

      private func drawnFace(in view: UIView) throws -> Face {
        var pending: [UIView] = [view]
        while !pending.isEmpty {
          let next = pending.removeFirst()
          if let label = next as? UILabel, label.text == WeightDocument.sample {
            return try Face(label.font)
          }
          pending.append(contentsOf: next.subviews)
        }
        return try #require(nil as Face?, "no label shows the text")
      }

      @Test(arguments: FontWeightTextStyle.all)
      func aTextIsDrawnInApplesSystemFontOfItsWeight(style: FontWeightTextStyle) async throws {
        for weight in allWeights {
          let view = try await openedPlayer(
            WeightDocument.data(weights: [weight], style: style))

          let expected = try Face.system(
            size: CGFloat(style.size), cssWeight: weight, italic: style.italic)
          let drawn = try drawnFace(in: view)
          #expect(drawn == expected, "weight \(weight)")
        }
      }

      @Test func aHostThatChangesOnlyTheWeightChangesTheLabelsFont() async throws {
        let style = FontWeightTextStyle(size: 17, italic: false)
        let (before, after): (Float, Float) = (400, 600)
        let view = try await openedPlayer(
          WeightDocument.data(namedWeight: before, style: style))

        #expect(await view.submit(.float(after), for: WeightDocument.weightName) == .accepted)
        try await waitUntil("the write is drawn", within: 120) { !view.isBusy }
        view.layoutIfNeeded()

        let expected = try Face.system(size: CGFloat(style.size), cssWeight: after, italic: false)
        #expect(try drawnFace(in: view) == expected)
      }
    }
  #endif
#endif
