#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Every number that a draw command hands to the canvas is held to the host's largest coordinate.
  @MainActor @Suite struct NativeDrawNumberLimitTests {
    /// A number of a text drawn along a path. An alpha is held to 0...1 when it is resolved.
    enum DrawNumber: CaseIterable {
      case geometry, strokeWidth, textSize, pathPoint
    }

    private typealias Op = NativeSwiftWireOpcode
    private static let largestCoordinate: Float = 500
    private static let componentID = 3

    /// The error of a document whose `number` is `value`, the others being small; nil if it loads.
    private static func refusal(
      _ number: DrawNumber, _ value: Float
    ) throws -> RemoteComposeNativeLimitError? {
      let session = try NativeSwiftDocumentSession.open(data: document(number, value))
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

    private static func document(_ number: DrawNumber, _ value: Float) -> Data {
      func float(_ own: DrawNumber) -> Float { own == number ? value : 1 }
      let (textID, pathID, side) = (7, 8, 200)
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
      for word in path { wire.int(Int(Int32(bitPattern: word))) }
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutContent).int(2)
      wire.u8(Op.layoutCanvas).int(componentID).int(-1)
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
      wire.u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd)
      return wire.data
    }

    @Test(arguments: DrawNumber.allCases)
    func aNumberOverTheLimitRefusesTheDocument(_ number: DrawNumber) throws {
      let tooLarge = Self.largestCoordinate + 1

      let refusal = try Self.refusal(number, tooLarge)

      #expect(
        refusal
          == .coordinateTooLarge(
            componentID: Self.componentID, field: "draw", actual: Double(tooLarge),
            maximum: Double(Self.largestCoordinate)))
    }

    @Test(arguments: DrawNumber.allCases)
    func aNumberAtTheLimitIsDrawn(_ number: DrawNumber) throws {
      let refusal = try Self.refusal(number, Self.largestCoordinate)

      #expect(refusal == nil)
    }
  }
#endif
