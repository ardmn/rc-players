#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Every number that a draw command hands to the canvas is held to the host's largest coordinate.
  @MainActor @Suite struct NativeDrawNumberLimitTests {
    /// The numbers of a text drawn along a path, in the order they are checked in. The alpha of a
    /// paint is held to 0...1 when it is resolved, that of an image is not.
    enum DrawNumber: CaseIterable {
      case geometry, strokeWidth, textSize, pathPoint
    }

    private typealias Op = NativeSwiftWireOpcode
    private static let largestCoordinate: Float = 500
    private static let componentID = 3
    /// Of the document, in pixels: within the limit.
    private static let side = 200

    /// The error that refuses the document of `data`; nil if it loads.
    private static func refusal(of data: Data) throws -> RemoteComposeNativeLimitError? {
      let session = try NativeSwiftDocumentSession.open(data: data)
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumCoordinateMagnitude: Double(largestCoordinate))
      do {
        _ = try NativeDocument(
          frame: .init(session: session, snapshot: try session.snapshot(), wallClock: nil),
          timeSeconds: 0, limits: limits)
        return nil
      } catch let error as RemoteComposeNativeLimitError {
        return error
      }
    }

    private static func textOnAPath(_ numbers: [DrawNumber: Float]) -> Data {
      func float(_ number: DrawNumber) -> Float { numbers[number] ?? 1 }
      let (textID, pathID) = (7, 8)
      let wire = NativeTestWire()
      wire.header(width: side, height: side)
      wire.u8(Op.dataText).int(textID).utf8("A")
      func command(_ token: Int) -> UInt32 { NativeTestWire.floatReferencePrefix | UInt32(token) }
      // As AndroidX's `PathData`, a line repeats the point it starts at.
      let path = [
        command(NativeSwiftPathCommand.move), Float(1).bitPattern, Float(1).bitPattern,
        command(NativeSwiftPathCommand.line), Float(1).bitPattern, Float(1).bitPattern,
        float(.pathPoint).bitPattern, Float(1).bitPattern,
      ]
      wire.u8(Op.dataPath).int(pathID).int(path.count)
      for pathWord in path { wire.int(Int(Int32(bitPattern: pathWord))) }
      wire.beginRoot()
      wire.u8(Op.layoutContent).int(2)
      wire.u8(Op.layoutCanvas).int(componentID).int(NativeTestWire.noAnimationID)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(side))
      }
      wire.u8(Op.canvasOperations)
      let paint = [
        (NativeTestWire.PaintKey.textSize, float(.textSize)),
        (NativeTestWire.PaintKey.strokeWidth, float(.strokeWidth)),
      ]
      wire.u8(Op.paintValues).int(2 * paint.count)
      for (key, number) in paint { wire.int(key).float(number) }
      wire.u8(Op.drawTextOnPath).int(textID).int(pathID).float(float(.geometry)).float(1)
      wire.end(4)
      return wire.data
    }

    private static func image(alpha: Float) throws -> Data {
      try ImagePlacementDocument.document([.landscape]) { wire in
        ImagePlacementDocument.image(0, .fit, alpha: Int(alpha.bitPattern), in: wire) {}
      }
    }

    /// The numbers from `first` on are too large, each another value: the error names the first.
    @Test(arguments: DrawNumber.allCases)
    func theFirstNumberOverTheLimitRefusesTheDocument(_ first: DrawNumber) throws {
      var numbers: [DrawNumber: Float] = [:]
      for (index, number) in DrawNumber.allCases.enumerated().drop(while: { $0.element != first }) {
        numbers[number] = Self.largestCoordinate + Float(index + 1)
      }

      let refusal = try Self.refusal(of: Self.textOnAPath(numbers))

      let actual = try #require(numbers[first])
      #expect(refusal == Self.tooLarge(actual, componentID: Self.componentID))
    }

    @Test(arguments: DrawNumber.allCases)
    func aNumberAtTheLimitIsAccepted(_ number: DrawNumber) throws {
      let refusal = try Self.refusal(of: Self.textOnAPath([number: Self.largestCoordinate]))

      #expect(refusal == nil)
    }

    @Test func theAlphaOfAnImageIsHeldToTheLimit() throws {
      let tooLarge = Self.largestCoordinate + 1

      let atTheLimit = try Self.refusal(of: Self.image(alpha: Self.largestCoordinate))
      let overTheLimit = try Self.refusal(of: Self.image(alpha: tooLarge))

      #expect(atTheLimit == nil)
      #expect(
        overTheLimit
          == Self.tooLarge(tooLarge, componentID: ImagePlacementDocument.firstImageID))
    }

    private static func tooLarge(
      _ actual: Float, componentID: Int
    ) -> RemoteComposeNativeLimitError {
      .coordinateTooLarge(
        componentID: componentID, field: "draw", actual: Double(actual),
        maximum: Double(largestCoordinate))
    }
  }
#endif
