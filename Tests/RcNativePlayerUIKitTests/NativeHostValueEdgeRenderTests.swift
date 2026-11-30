#if canImport(UIKit)
  import Foundation
  import Testing
  import RcNativePlayerTestDocuments
  import UIKit

  @_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// Every value a host may write renders on UIKit with finite component frames, on the Kotlin
  /// `RcHostValueEdgeRenderTest` documents; documents that abuse the frame budget stay refused.
  @MainActor @Suite(.serialized, .timeLimit(.minutes(10))) struct NativeHostValueEdgeRenderTests {
    typealias EdgeFixtures = NativeHostValueEdgeFixtures
    typealias Documents = NativeHostValueDocuments
    typealias Render = UIKitHostValueRender

    /// The non-finite floats, a value past any coordinate limit, and a negative zero.
    static let edgeFloats: [Float] = [.nan, .infinity, -.infinity, 1e9, -0.0]

    /// 100 KB of one word, of words, and of four-byte characters: each far past AndroidX's
    /// 4,000-byte document string (`Limits.MAX_STRING_SIZE`).
    static let edgeTexts = [
      String(repeating: "x", count: 100_000), String(repeating: "word ", count: 20_000),
      String(repeating: NativeHostStrings.emoji, count: 25_000),
    ]

    @Test(arguments: try EdgeFixtures.names(of: .float))
    func everyFloatConsumerRendersNonFiniteAndHugeHostValues(_ fixture: String) async throws {
      for hostFloat in Self.edgeFloats {
        let document = try EdgeFixtures.data(fixture)

        try await Render.render(
          document, writing: .float(hostFloat), to: EdgeFixtures.floatName,
          label: "\(fixture) with \(hostFloat)")
      }
    }

    @Test(arguments: try EdgeFixtures.names(of: .text))
    func everyTextConsumerRendersAHundredKilobyteHostString(_ fixture: String) async throws {
      for hostText in Self.edgeTexts {
        let document = try EdgeFixtures.data(fixture)

        try await Render.render(
          document, writing: .text(hostText), to: EdgeFixtures.textName,
          label: "\(fixture) with \(hostText.utf8.count) bytes")
      }
    }

    /// A host string over the 192 KiB of text one frame may lay out counts as the longest text a
    /// document can make (`longestDocumentTextBytes`) and renders, as AndroidX shows it
    /// (`AndroidRemoteContext.setNamedStringOverride`).
    @Test(arguments: EdgeFixtures.longTextNames)
    func aHostStringOverTheTextBudgetRenders(_ fixture: String) async throws {
      let hostText = NativeHostStrings.overTheTextBudget
      #expect(hostText.utf8.count > RemoteComposeNativeExecutionLimits.default.maximumTextBytes)

      try await Render.render(
        try EdgeFixtures.data(fixture), writing: .text(hostText), to: EdgeFixtures.textName,
        label: "\(fixture) with \(hostText.utf8.count) bytes")
    }

    /// A negative fill fraction lays out as no width and an infinite one as the parent's
    /// (`NativeLayoutDimension.resolve`), as on AppKit: a resolved value never fails the frame.
    @Test(arguments: Documents.unusualFillFractions)
    func aNegativeOrInfiniteFillFractionDraws(_ fraction: Float) async throws {
      let side = CGFloat(Documents.documentSide)

      let player = try await Render.open(
        Documents.fillBox(fraction: fraction), size: CGSize(width: side, height: side),
        label: "\(fraction)")

      #expect(player.errors.isEmpty, "\(fraction): \(player.errors)")
      #expect(!Render.showsTheErrorLabel(player.view), "\(fraction)")
      let box = try #require(
        Render.component(Documents.fillBoxID, in: player.view), "\(fraction): no box")
      let width = box.frame.width
      #expect(width.isFinite && (0...side).contains(width), "\(fraction): \(width)")
    }

    /// A host's NaN, infinite, huge or negative text size or weight renders, as the core and the
    /// Kotlin player take it (`rcTextSizePixels`, `rcFontWeight`): a NaN or negative size is
    /// Android's 12 px (hwui `jni/Paint.cpp:1001`) and a NaN weight the normal 400.
    @Test(arguments: Documents.unusualTextSizesAndWeights)
    func aHostTextSizeOrWeightRenders(_ sizeAndWeight: Float) async throws {
      let size = CGSize(
        width: Documents.documentSide, height: Documents.hostTextDocumentHeight)
      let player = try await Render.open(
        Documents.hostTextSizeAndWeight(), size: size, label: "\(sizeAndWeight)")

      let result = await player.view.submit(
        .float(sizeAndWeight), for: Documents.hostTextFloatName)
      try await Render.drawSettled(player.view, label: "\(sizeAndWeight)")

      #expect(result == .accepted, "\(sizeAndWeight)")
      #expect(player.errors.isEmpty, "\(sizeAndWeight): \(player.errors)")
      #expect(!Render.showsTheErrorLabel(player.view), "\(sizeAndWeight)")
    }

    /// A host's huge width is clamped to the parent, as AndroidX's measure clamps an exact size to
    /// the maximum constraint (`BaseModernMeasurePolicy.measure`, `LegacyMeasurePolicy.measure`).
    @Test func aHugeHostWidthFillsTheParent() async throws {
      let rendered = try await Render.render(
        try EdgeFixtures.data("width"), writing: .float(1e9), to: EdgeFixtures.floatName,
        label: "width 1e9")

      #expect(rendered.canvasFrame?.width == EdgeFixtures.size.width)
    }

    /// A NaN offset reads 0, as Java's `(int)` cast in AndroidX reads it.
    @Test func aNaNHostOffsetReadsZero() async throws {
      let nanOffset = try await Render.render(
        try EdgeFixtures.data("offset"), writing: .float(.nan), to: EdgeFixtures.floatName,
        label: "offset NaN")
      let zeroOffset = try await Render.render(
        try EdgeFixtures.data("offset"), writing: .float(0), to: EdgeFixtures.floatName,
        label: "offset 0")

      #expect(nanOffset.canvasFrame != nil)
      #expect(nanOffset.canvasFrame == zeroOffset.canvasFrame)
    }

    // MARK: - Hostile documents are still refused

    /// AndroidX's longest document string (`Limits.MAX_STRING_SIZE`) shown by enough texts to pass
    /// the 192 KiB of text one frame may show: the document is refused, not laid out.
    @Test func aDocumentRepeatingItsTextPastTheBudgetIsRefused() async throws {
      let limit = RemoteComposeNativeExecutionLimits.default.maximumTextBytes
      let longestString = NativeSwiftDocumentDecoder.maximumStringBytes
      let document = Documents.repeatedDocumentText(
        textBytes: longestString, textCount: limit / longestString + 1)

      let error = try await Render.refusal(of: document)

      #expect(error.contains("UTF-8 bytes; the limit is \(limit)"), "\(error)")
    }

    /// A document of more nodes than the budget is refused (the core's decoder, sharing the
    /// player's limit, refuses it first), whatever its values.
    @Test func aDocumentOverTheNodeBudgetIsRefused() async throws {
      let limit = RemoteComposeNativeExecutionLimits.default.maximumNodeCount
      let nodesPerBox = 2
      let document = Documents.boxes(limit / nodesPerBox + 1)

      let error = try await Render.refusal(of: document)

      #expect(error.contains("Node count exceeds \(limit)"), "\(error)")
    }

    // MARK: - The same write

    /// A failed write is recognised by its value on the next open (`failedWrites`,
    /// `takenHostWrites`), so a NaN equals any NaN there, as Kotlin's boxed `==` compares floats
    /// (`floatToIntBits`).
    @Test func aNaNWriteIsTheSameValueAsAnyNaN() {
      let otherPayloadNaN = Float(bitPattern: Float.nan.bitPattern | 1)

      #expect(NativeSwiftNamedValue.float(.nan).isSameValue(as: .float(otherPayloadNaN)))
      #expect(NativeSwiftNamedValue.floatArray([1, .nan]).isSameValue(as: .floatArray([1, .nan])))
      #expect(
        NativeSwiftNamedValue.integer(3, float: .nan).isSameValue(as: .integer(3, float: .nan)))
    }

    /// Kotlin's boxed `==` tells 0 from -0 (`floatToIntBits`), unlike IEEE `==`.
    @Test func zeroIsNotTheSameWriteAsNegativeZero() {
      #expect(!NativeSwiftNamedValue.float(0).isSameValue(as: .float(-0.0)))
    }

    @Test func differentWritesAreNotTheSame() {
      #expect(!NativeSwiftNamedValue.float(.nan).isSameValue(as: .float(1)))
      #expect(!NativeSwiftNamedValue.integer(3, float: nil).isSameValue(as: .integer(3, float: 3)))
      #expect(!NativeSwiftNamedValue.floatArray([.nan]).isSameValue(as: .floatArray([.nan, 1])))
      #expect(!NativeSwiftNamedValue.float(1).isSameValue(as: .text("1")))
      #expect(NativeSwiftNamedValue.text("a").isSameValue(as: .text("a")))
    }

    // MARK: - Draw commands on UIKit

    /// A UIKit draw command holds its coordinates and path to the coordinate limit.
    @Test func aHugeDrawIsClampedToTheCoordinateLimit() {
      let limit: Float = 10
      let far: Float = 1e9
      let limits = RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: Double(limit))
      let rect = NativeTestDrawCommands.rect(-far, 0, far, 5, path: [far, -far])

      let command = NativeDrawCommand(rect, limits: limits)

      let clampedLimit = CGFloat(limit)
      #expect(command.values == [-clampedLimit, 0, clampedLimit, 5])
      #expect(command.path.first?.values == [clampedLimit, -clampedLimit])
    }
  }

  /// Opens documents in a UIKit player view and reads what it shows.
  @MainActor enum UIKitHostValueRender {
    /// The longest a document may take to open or settle on a loaded simulator.
    static let settleSeconds: TimeInterval = 60
    /// Frames drawn after a write: enough for a frame scheduled by the write to land.
    static let framesAfterAWrite = 4

    /// A player view and the errors it has reported.
    @MainActor final class Player {
      /// Held by the view's error handler, which the view's init may already call.
      final class ErrorLog {
        var errors: [RemoteComposeNativePlayerError] = []
      }

      let view: RemoteComposeNativePlayerView
      private let errorLog: ErrorLog
      var errors: [RemoteComposeNativePlayerError] { errorLog.errors }

      init(data: Data, size: CGSize) {
        let errorLog = ErrorLog()
        self.errorLog = errorLog
        view = RemoteComposeNativePlayerView(
          data: data, resourceResolver: nil, onError: { errorLog.errors.append($0) })
        view.frame = CGRect(origin: .zero, size: size)
      }
    }

    /// A player view showing `data` at `size`, once it has opened.
    static func open(_ data: Data, size: CGSize, label: String) async throws -> Player {
      let player = Player(data: data, size: size)
      try await waitUntil("\(label) opens", within: settleSeconds) {
        !player.view.isOpeningDocument && !player.view.isBusy
      }
      player.view.layoutIfNeeded()
      return player
    }

    /// Waits for `view` to settle, then lays it out and draws one frame.
    @discardableResult
    static func drawSettled(_ view: RemoteComposeNativePlayerView, label: String) async throws
      -> UIImage
    {
      try await waitUntil("\(label) settles", within: settleSeconds) { !view.isBusy }
      view.setNeedsLayout()
      view.layoutIfNeeded()
      return UIGraphicsImageRenderer(size: view.bounds.size).image {
        view.layer.render(in: $0.cgContext)
      }
    }

    struct Rendered {
      let canvasFrame: CGRect?
    }

    /// Opens `document`, writes `hostValue` to `hostName`, and requires the write accepted,
    /// nothing reported, the document shown rather than the error label, every component frame
    /// finite, and a few frames drawn.
    @discardableResult
    static func render(
      _ document: Data, writing hostValue: RemoteComposeNativeNamedValue, to hostName: String,
      label: String
    ) async throws -> Rendered {
      let size = NativeHostValueEdgeFixtures.size
      let player = try await open(document, size: size, label: label)
      #expect(player.errors.isEmpty, "\(label) before the write: \(player.errors)")

      #expect(await player.view.submit(hostValue, for: hostName) == .accepted, "\(label)")
      for _ in 0..<framesAfterAWrite {
        let frame = try await drawSettled(player.view, label: label)
        #expect(frame.size == size, "\(label)")
      }

      #expect(player.errors.isEmpty, "\(label): \(player.errors)")
      #expect(!showsTheErrorLabel(player.view), "\(label) shows the error label")
      for component in components(in: player.view) {
        let frame = component.frame
        let edges = [frame.minX, frame.minY, frame.width, frame.height]
        let edgesAreFinite = edges.allSatisfy(\.isFinite)
        #expect(edgesAreFinite, "\(label): a component at \(frame)")
      }
      let canvas = component(NativeHostValueEdgeFixtures.canvasID, in: player.view)
      return Rendered(canvasFrame: canvas?.frame)
    }

    /// The error the player reports for `data`, which it must refuse rather than show.
    static func refusal(of data: Data) async throws -> String {
      let side = CGFloat(NativeHostValueDocuments.documentSide)
      let refusalSeconds: TimeInterval = 120
      let player = Player(data: data, size: CGSize(width: side, height: side))
      try await waitUntil("the refusal", within: refusalSeconds) {
        !player.view.isOpeningDocument && !player.view.isBusy && !player.errors.isEmpty
      }
      #expect(showsTheErrorLabel(player.view), "the refused document is not reported on screen")
      return player.errors.map { String(describing: $0) }.joined(separator: "; ")
    }

    /// Whether the player shows its own error label, not a label inside the document.
    static func showsTheErrorLabel(_ view: RemoteComposeNativePlayerView) -> Bool {
      view.subviews.contains { ($0 as? UILabel)?.isHidden == false }
    }

    /// Every component view under `view`.
    static func components(in view: UIView) -> [NativeComponentView] {
      view.subviews.flatMap { subview in
        [subview as? NativeComponentView].compactMap { $0 } + components(in: subview)
      }
    }

    /// The component view of `componentID` under `view`.
    static func component(_ componentID: Int, in view: UIView) -> NativeComponentView? {
      components(in: view).lazy.compactMap { $0.descendant(withID: componentID) }.first
    }
  }
#endif
