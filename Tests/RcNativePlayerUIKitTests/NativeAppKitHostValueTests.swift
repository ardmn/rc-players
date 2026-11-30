#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// Values AndroidX takes (a host's NaN, infinite, huge or long value, a document's non-finite
  /// fill or float) render through the AppKit frame policy and capture rather than fail the frame.
  @MainActor @Suite struct NativeAppKitHostValueTests {
    typealias Documents = NativeHostValueDocuments
    typealias EdgeFixtures = NativeHostValueEdgeFixtures

    /// The non-finite floats, and ±1e30, far past any coordinate or canvas limit.
    nonisolated static let nonFiniteAndHugeFloats: [Float] = [
      .nan, .infinity, -.infinity, 1e30, -1e30,
    ]

    /// Runs the AppKit frame policy over the session's frame at time 0.
    static func evaluateFrame(of session: NativeSwiftDocumentSession) throws {
      let snapshot = try session.snapshot(timeSeconds: 0)
      _ = try NativeMacPolicy.evaluate(snapshot, compatibility: .compatible)
    }

    /// A host string over the 192 KiB a frame's own text may take: `setString` takes it, as
    /// AndroidX's `setNamedStringOverride` does, so the frame must render it.
    @Test(arguments: EdgeFixtures.longTextNames)
    func aHostStringOverTheTextBudgetRenders(_ fixture: String) throws {
      let session = try NativeSwiftDocumentSession.open(data: EdgeFixtures.data(fixture))

      let accepted = session.setString(
        NativeHostStrings.overTheTextBudget, for: EdgeFixtures.textName)

      #expect(accepted)
      #expect(throws: Never.self, "\(fixture)") { try Self.evaluateFrame(of: session) }
    }

    @Test(arguments: nonFiniteAndHugeFloats)
    func aNonFiniteOrHugeHostPaddingRenders(_ padding: Float) throws {
      let session = try NativeSwiftDocumentSession.open(data: EdgeFixtures.data("padding"))

      let accepted = session.setFloat(padding, for: EdgeFixtures.floatName)

      #expect(accepted)
      #expect(throws: Never.self, "\(padding)") { try Self.evaluateFrame(of: session) }
    }

    /// A host's NaN, infinite, huge or negative text size or weight renders, as the core and the
    /// Kotlin player take it (`rcTextSizePixels`, `rcFontWeight`): a NaN or negative size is
    /// Android's 12 px (hwui `jni/Paint.cpp:1001`) and a NaN weight the normal 400.
    @Test(arguments: Documents.unusualTextSizesAndWeights)
    func aHostTextSizeOrWeightRenders(_ sizeAndWeight: Float) throws {
      let session = try NativeSwiftDocumentSession.open(data: Documents.hostTextSizeAndWeight())

      let accepted = session.setFloat(sizeAndWeight, for: Documents.hostTextFloatName)

      #expect(accepted)
      #expect(throws: Never.self, "\(sizeAndWeight)") { try Self.evaluateFrame(of: session) }
    }

    /// A negative fill fraction lays out as no width and an infinite one as the parent's
    /// (`NativeLayoutDimension.resolve`): a resolved value never fails the frame by itself.
    @Test(arguments: Documents.unusualFillFractions)
    func aNegativeOrInfiniteFillFractionDraws(_ fraction: Float) throws {
      let document = Documents.fillBox(fraction: fraction)

      let frame = try NativeAppKitWindowController.renderFrame(data: document)

      let box = try #require(
        frame.tree.first { $0["id"] as? Int == Documents.fillBoxID }, "\(frame.tree)")
      let width = try #require(box["width"] as? Double)
      let parentWidth = Double(Documents.documentSide)
      #expect(width.isFinite && (0...parentWidth).contains(width), "\(fraction): \(box)")
    }

    /// The bitmap ``aNonFiniteOrHugeBitmapDestinationDoesNotTrap(_:scaleType:)`` draws: 2:1, so
    /// fitting it scales one side by 2.
    static let bitmapWidth = 8
    static let bitmapHeight = 4
    /// Past half of `Int.max` (about 4.6e18), so doubling it as an `Int` would overflow.
    nonisolated static let overflowingDestinationEdge: Float = 4e18
    /// A small finite bottom edge, so one destination is non-finite or huge on one axis only.
    nonisolated static let finiteDestinationBottom: Float = 2

    /// Destinations `[0, 0, right, bottom]` whose right edge, and the bottom too or not, is
    /// non-finite or huge.
    nonisolated static let unusualBitmapDestinations: [[Float]] =
      (nonFiniteAndHugeFloats + [overflowingDestinationEdge]).flatMap { edge in
        [[0, 0, edge, edge], [0, 0, edge, finiteDestinationBottom]]
      }

    /// A non-finite `DrawBitmapScaled` destination draws nothing, as Skia's `quickReject` rejects
    /// it, and a huge one never traps converting to `Int`, whatever the scale type.
    @Test(
      arguments: unusualBitmapDestinations,
      Array(NativeSwiftImageScaleType.none...NativeSwiftImageScaleType.fixed))
    func aNonFiniteOrHugeBitmapDestinationDoesNotTrap(_ destination: [Float], scaleType: Int)
      throws
    {
      let png = try Self.transparentPNG(width: Self.bitmapWidth, height: Self.bitmapHeight)
      let document = Documents.scaledBitmap(
        png: png, width: Self.bitmapWidth, height: Self.bitmapHeight, destination: destination,
        scaleType: scaleType, scaleFactor: destination[2])

      let frame = try NativeAppKitWindowController.renderFrame(data: document)

      #expect(!frame.png.isEmpty, "\(destination), scale type \(scaleType)")
    }

    static func transparentPNG(width: Int, height: Int) throws -> Data {
      let bitsPerChannel = 8
      let rgbaChannels = 4
      let pixels = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
          bitsPerSample: bitsPerChannel, samplesPerPixel: rgbaChannels, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      return try #require(pixels.representation(using: .png, properties: [:]))
    }

    /// A probed NaN or infinity (`0/0`, `±1/0`) is reported as `Float.toString` spells it, as
    /// `rc2json` does, since `JSONSerialization` raises on a non-finite number.
    @Test func aNonFiniteProbedFloatIsReportedAsItsFloatToStringSpelling() throws {
      let notANumber = Documents.Quotient(floatID: 700, dividend: 0, divisor: 0)
      let infinity = Documents.Quotient(floatID: 701, dividend: 1, divisor: 0)
      let negativeInfinity = Documents.Quotient(floatID: 702, dividend: -1, divisor: 0)
      let oneAndAHalf = Documents.Quotient(floatID: 703, dividend: 3, divisor: 2)
      let quotients = [notANumber, infinity, negativeInfinity, oneAndAHalf]
      let probe = NativeMacValueRequest(floats: quotients.map { String($0.floatID) })

      let frame = try NativeAppKitWindowController.renderFrame(
        data: Documents.quotients(quotients), values: probe)

      let values = try #require(frame.values)
      let report: [String: Any] = ["tree": frame.tree, "values": values, "records": frame.records]
      #expect(JSONSerialization.isValidJSONObject(report))
      let floats = try #require(values["floats"] as? [String: Any])
      #expect(floats[String(notANumber.floatID)] as? String == "NaN", "\(floats)")
      #expect(floats[String(infinity.floatID)] as? String == "Infinity", "\(floats)")
      #expect(floats[String(negativeInfinity.floatID)] as? String == "-Infinity", "\(floats)")
      #expect(floats[String(oneAndAHalf.floatID)] as? Double == 1.5, "\(floats)")
    }
  }
#endif
