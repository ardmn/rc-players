#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// What a layout motion tick costs when many components move at once.
  @MainActor @Suite struct NativeLayoutMotionCostTests {
    typealias Op = NativeSwiftWireOpcode
    typealias Document = LayoutMotionDocument

    /// Boxes in the column, every one moving: a long list resizing at once.
    static let movingBoxCount = 500
    static let firstBoxID = 1_000
    static let boxHeight: Float = 1
    static let targetWidth: Float = 80
    /// Ticks measured, 10 ms apart inside the 300 ms default motion.
    static let measuredTicks = 20
    static let tickStepMilliseconds: Double = 10
    /// One display frame at 60 Hz: a tick must leave the rest of the frame to the app.
    static let frameBudgetSeconds: TimeInterval = 1.0 / 60

    /// A column of `movingBoxCount` boxes whose widths all read `USER:v`.
    static func columnOfMovingBoxes() -> Data {
      let wire = NativeTestWire()
      wire.header(width: Document.side, height: Document.side)
      wire.u8(Op.dataFloat).int(Document.widthVariableID).float(0)
      wire.named(
        Document.widthVariableID, NativeTestWire.NamedType.float, "USER:\(Document.widthName)")
      wire.beginRoot()
      wire.u8(Op.layoutColumn).int(Document.columnID).int(NativeTestWire.noAnimationID)
        .int(Document.horizontalPositioning).int(Document.verticalPositioning).float(0)
      wire.u8(Op.layoutContent).int(Document.columnID + Document.contentIDOffset)
      for index in 0..<movingBoxCount {
        let boxID = firstBoxID + index
        wire.u8(Op.layoutBox).int(boxID).int(NativeTestWire.noAnimationID)
          .int(Document.horizontalPositioning).int(Document.verticalPositioning)
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
          .int(NativeTestWire.reference(Document.widthVariableID))
        wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
        wire.u8(Op.layoutContent).int(boxID + Document.contentIDOffset)
        // Closes the box content and the box.
        wire.end(2)
      }
      // Closes the column content, the column and the root.
      wire.end(3)
      return wire.data
    }

    @Test func aTickMovingFiveHundredBoxesFitsInOneFrame() async throws {
      let driver = try await LayoutMotionPlayer(data: Self.columnOfMovingBoxes())
      try await driver.writeWidth(Self.targetWidth)
      try await driver.showFrame(atMilliseconds: 0)
      try #require(driver.player.hasLayoutMotion, "the boxes are not moving")

      var slowest: TimeInterval = 0
      for tick in 1...Self.measuredTicks {
        driver.setClock(milliseconds: Self.tickStepMilliseconds * Double(tick))
        let start = CACurrentMediaTime()
        driver.tick()
        slowest = max(slowest, CACurrentMediaTime() - start)
      }

      let slowestMilliseconds = slowest * 1_000
      print("layout motion tick, \(Self.movingBoxCount) boxes: slowest \(slowestMilliseconds) ms")
      #expect(driver.player.hasLayoutMotion)
      #expect(slowest < Self.frameBudgetSeconds, "slowest tick \(slowestMilliseconds) ms")
    }
  }
#endif
