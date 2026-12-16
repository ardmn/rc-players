#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A capture reports the values of the frame it painted, not a later resolution's: a cycle moves
  /// on with every pass.
  @MainActor @Suite struct NativeAppKitCaptureValuesTests {
    /// The integer of the cycle: I60 = [70] + 1.
    private static let cycleIntegerID = 60
    /// The float of the cycle: F70 = [60] + 1.
    private static let cycleFloatID = 70
    /// A float over `ANIMATION_TIME`, so every snapshot resolves again.
    private static let clockFloatID = 71

    /// `RcValueOrderReferenceTest.aCycleThroughBothViewsAdvancesOncePerPass`'s cycle, painted.
    private static func liveCycleDocument() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let integerAdd = NativeSwiftIntegerOperator.offset + NativeSwiftIntegerOperator.add
      let floatAdd = Int(
        Int32(bitPattern: NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.add)))
      func reference(_ id: Int) -> Int {
        Int(Int32(bitPattern: NativeSwiftFloatExpression.referenceWord(UInt32(id))))
      }
      let wire = NativeTestWire()
      wire.header(width: 100, height: 100)
      // Mask 0b101: word 0 is a variable, word 2 an operator.
      wire.u8(Op.integerExpression).int(cycleIntegerID).int(0b101).int(3)
        .int(cycleFloatID).int(1).int(integerAdd)
      wire.u8(Op.animatedFloat).int(cycleFloatID).int(3).int(reference(cycleIntegerID)).float(1)
        .int(floatAdd)
      wire.u8(Op.animatedFloat).int(clockFloatID).int(1)
        .int(reference(NativeSwiftSystemVariables.animationTime))
      wire.u8(Op.layoutRoot).int(1)
      wire.box(id: 10, size: 50)
      wire.u8(Op.containerEnd)
      return wire.data
    }

    /// `RcValueOrderReferenceTest.aCycleThroughBothViewsAdvancesOncePerPass`: opening and one
    /// frame are two passes, I60 = 3 and F70 = 4.
    @Test(arguments: [0.0, 0.5])
    func aCaptureReportsTheValuesOfTheFrameItPainted(timeSeconds: TimeInterval) throws {
      let cycleDocument = Self.liveCycleDocument()
      let session = try NativeSwiftDocumentSession.open(data: cycleDocument)
      // A static document would reuse its snapshot and hide a second resolution.
      try #require(try session.snapshot(timeSeconds: 0).needsContinuousFrames)
      let frame = try NativeAppKitWindowController.renderFrame(
        data: cycleDocument, timeSeconds: timeSeconds, executionLimits: .init(),
        values: NativeMacValueRequest(
          floats: [String(Self.cycleFloatID)], integers: [String(Self.cycleIntegerID)]))
      let floats = frame.values?["floats"] as? [String: Double]
      let integers = frame.values?["integers"] as? [String: Int]
      let seen = [
        Double(integers?[String(Self.cycleIntegerID)] ?? -1),
        floats?[String(Self.cycleFloatID)] ?? -1,
      ]
      #expect(seen == [3, 4], "Kotlin I60 = 3, F70 = 4; Swift \(seen)")
    }
  }
#endif
