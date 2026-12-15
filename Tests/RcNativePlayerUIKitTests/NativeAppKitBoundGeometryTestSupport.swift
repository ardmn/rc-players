#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The errors a player reported, in order.
  final class ErrorLog { var errors: [String] = [] }

  extension NSView {
    /// The view of the document component `componentID` in this view's subtree.
    func componentView(withID componentID: Int) -> NSView? {
      let identifier = nativeComponentAccessibilityIdentifier(componentID: componentID)
      if accessibilityIdentifier() == identifier { return self }
      return subviews.lazy.compactMap { $0.componentView(withID: componentID) }.first
    }
  }

  /// A box in a horizontally scrolling row, so its parent never clamps it, whose width the
  /// document computes from the box's own measured width (or the player's, `twiceThePlayerWidth`).
  enum BoundGeometryDocument {
    static let boxID = 10
    /// The step a growing box adds per pass.
    static let step: Float = 20
    /// The width the settling boxes stop at.
    static let limit: Float = 100
    /// The two widths of the alternating box add up to this.
    static let alternationTotal: Float = 150
    /// Passes in a `threePassCycle` before its width repeats.
    static let threePassPeriod = 3

    static let documentSize = (width: 200, height: 60)
    /// A player width other than the document's.
    static let resizedPlayerWidth: CGFloat = 260
    static let boxHeight: Float = 20
    /// Opaque red, in RGBA.
    private static let boxColor: [Float] = [1, 0, 0, 1]
    private static let rowID = 30
    private static let rowContentID = 31
    private static let widthID = 40
    private static let measuredWidthID = 41
    /// The row's scroll position, maximum and notch maximum.
    private static let scrollFloatIDs = [50, 51, 52]
    private static let scrollNotchMaximumID = scrollFloatIDs[2]
    private static let wallClockTextID = 60
    private static let continuousClockTextID = 61
    private static let wakeSecondsID = 70

    enum Geometry: Equatable {
      /// width = min(m + settlingStep(passes), limit): from the document's first frame, `passes`
      /// changing passes reach `limit`.
      case settles(inPasses: Int)
      /// width = alternationTotal − m.
      case alternation
      /// width = (m mod threePassPeriod × step) + step.
      case threePassCycle
      /// width = m + step.
      case growthWithoutLimit
      /// width = 2 × the player's measured width, so it follows the player's size.
      case twiceThePlayerWidth

      /// The width the document resolves after measuring the box at `measured`.
      func nextWidth(measuring measured: CGFloat) -> CGFloat {
        let measured = Float(measured)
        let cycleLength = Float(threePassPeriod) * step
        return switch self {
        case .settles(let passes): CGFloat(min(measured + settlingStep(passes), limit))
        case .alternation: CGFloat(alternationTotal - measured)
        case .threePassCycle: CGFloat(measured.truncatingRemainder(dividingBy: cycleLength) + step)
        case .growthWithoutLimit: CGFloat(measured + step)
        case .twiceThePlayerWidth: CGFloat(measured * 2)
        }
      }

      /// The width after `passes` passes from the document's first frame.
      func width(afterPasses passes: Int) -> Double {
        Double((0..<passes).reduce(firstFrameWidth) { width, _ in nextWidth(measuring: width) })
      }

      /// The box's width before the host measures it: the measured width reads 0 until published,
      /// and the first frame's settle pass (Kotlin `RcSettledLayout`) publishes the box's own
      /// resolved width once.
      private var firstFrameWidth: CGFloat { nextWidth(measuring: nextWidth(measuring: 0)) }
    }

    /// The step of a box that settles in `passes` passes: the first frame takes two steps from 0
    /// and the passes the rest, rounded up so the last pass reaches `limit`.
    private static func settlingStep(_ passes: Int) -> Float {
      (limit / Float(passes + 2)).rounded(.up)
    }

    /// The `WAKE_IN` a document asks its host for.
    enum Wake {
      /// A fixed number of seconds, in every frame.
      case after(seconds: Float)
      /// `seconds` only in a frame that measured the box at `width`; before that a negative
      /// number, which asks for no wake.
      case onceTheBoxIsAt(width: Float, seconds: Float)
    }

    /// The document for `geometry`; one that `readsTheWallClock` also formats the wall clock's
    /// seconds, so it asks its host for a wake once a second, and one that `animates` formats the
    /// continuous clock, so it asks for a new frame on every display refresh.
    static func data(
      _ geometry: Geometry, readsTheWallClock: Bool = false, animates: Bool = false,
      wake: Wake? = nil
    ) -> Data {
      let measuredID = geometry == .twiceThePlayerWidth ? NativeTestWire.rootComponentID : boxID
      return document(
        measuring: measuredID, widthWords: expression(geometry),
        readsTheWallClock: readsTheWallClock, animates: animates, wake: wake)
    }

    /// Widths the box takes before it settles on the last, coming back to an earlier width on the
    /// way: a measurement seen before is no cycle while the document's values still change.
    static let widthsRepeatingBeforeTheySettle: [Float] = [10, 20, 20, 40, 40, 20, 20, 60, 60, 60]

    /// A box that binds its measured width but takes `widths` one resolution after another: a
    /// chain of floats, each read before the resolution rewrites it with the next one's value.
    static func data(widthsBeforeSettling widths: [Float]) -> Data {
      let chainIDs = widths.indices.map { firstChainFloatID + $0 }
      let measured = NativeTestWire.reference(measuredWidthID)
      // The chain's head plus 0 × (the box's measured width + the row's measured scroll notch
      // maximum): bound to both measurements, yet neither changes the width.
      let notchMaximum = NativeTestWire.reference(scrollNotchMaximumID)
      let widthWords = [
        NativeTestWire.reference(chainIDs[0]), measured, notchMaximum,
        math(NativeSwiftFloatOperator.add), literal(0), math(NativeSwiftFloatOperator.mul),
        math(NativeSwiftFloatOperator.add),
      ]
      return document(
        measuring: boxID, widthWords: widthWords,
        beforeWidth: { wire in
          for (floatID, width) in zip(chainIDs, widths) {
            wire.u8(NativeSwiftWireOpcode.dataFloat).int(floatID).float(width)
          }
        },
        afterWidth: { wire in
          for (floatID, nextID) in zip(chainIDs, chainIDs.dropFirst()) {
            wire.u8(NativeSwiftWireOpcode.animatedFloat).int(floatID).int(1)
              .int(NativeTestWire.reference(nextID))
          }
        })
    }

    private static let firstChainFloatID = 101

    /// A box that grows a `step` per pass up to a limit that starts at `limitBeforeTheClick` and
    /// that a click on the box raises to `limitAfterTheClick`: geometry that settles, then needs
    /// settling again in the click's new frame at the same player size.
    static func data(limitBeforeTheClick: Float, limitAfterTheClick: Float) -> Data {
      let widthWords = [
        NativeTestWire.reference(measuredWidthID), literal(step),
        math(NativeSwiftFloatOperator.add), NativeTestWire.reference(clickedLimitID),
        math(NativeSwiftFloatOperator.min),
      ]
      return document(
        measuring: boxID, widthWords: widthWords,
        beforeWidth: { wire in
          wire.u8(NativeSwiftWireOpcode.dataFloat).int(clickedLimitID).float(limitBeforeTheClick)
        },
        boxClick: { wire in
          wire.u8(NativeSwiftWireOpcode.modifierClick)
          wire.u8(NativeSwiftWireOpcode.valueFloatChangeAction).int(clickedLimitID)
            .float(limitAfterTheClick)
          wire.u8(NativeSwiftWireOpcode.containerEnd)
        })
    }

    private static let clickedLimitID = 80

    /// The box document whose width is `widthWords` and whose measured float reads the width of
    /// `measuredID`, with the floats `beforeWidth` and `afterWidth` write around the width's and
    /// the box modifiers `boxClick` writes; one that `readsTheWallClock` also formats the wall
    /// clock's seconds, one that `animates` the continuous clock's, and `wake` its `WAKE_IN`.
    private static func document(
      measuring measuredID: Int, widthWords: [Int],
      readsTheWallClock: Bool = false, animates: Bool = false, wake: Wake? = nil,
      beforeWidth: (NativeTestWire) -> Void = { _ in },
      afterWidth: (NativeTestWire) -> Void = { _ in },
      boxClick: (NativeTestWire) -> Void = { _ in }
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSize.width, height: documentSize.height)
      if readsTheWallClock {
        wire.u8(Op.textFromFloat).int(wallClockTextID)
          .int(NativeTestWire.reference(NativeSwiftSystemVariables.timeInSeconds)).int(0).int(0)
      }
      if animates {
        wire.u8(Op.textFromFloat).int(continuousClockTextID)
          .int(NativeTestWire.reference(NativeSwiftSystemVariables.continuousSeconds)).int(0).int(0)
      }
      for floatID in scrollFloatIDs { wire.u8(Op.dataFloat).int(floatID).float(0) }
      wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width).int(measuredID)
        .int(measuredWidthID)
      beforeWidth(wire)
      wire.u8(Op.animatedFloat).int(widthID).int(widthWords.count)
      for expressionWord in widthWords { wire.int(expressionWord) }
      afterWidth(wire)
      switch wake {
      case .after(let seconds): wire.u8(Op.wakeIn).float(seconds)
      case .onceTheBoxIsAt(let width, let seconds):
        let wakeWords = [
          NativeTestWire.reference(measuredWidthID), literal(width - seconds),
          math(NativeSwiftFloatOperator.sub),
        ]
        wire.u8(Op.animatedFloat).int(wakeSecondsID).int(wakeWords.count)
        for wakeWord in wakeWords { wire.int(wakeWord) }
        wire.u8(Op.wakeIn).int(NativeTestWire.reference(wakeSecondsID))
      case nil: break
      }
      wire.beginRoot()
      wire.u8(Op.layoutRow).int(rowID).int(0)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
      for floatID in scrollFloatIDs { wire.int(NativeTestWire.reference(floatID)) }
      wire.end()
      wire.u8(Op.layoutContent).int(rowContentID)
      wire.u8(Op.layoutBox).int(boxID).int(NativeTestWire.noAnimationID).int(1).int(1)
        .u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(NativeTestWire.reference(widthID))
        .u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
      boxClick(wire)
      paintBox(on: wire)
      // Closes the box, the row's content, the row and the root.
      wire.end(4)
      return wire.data
    }

    /// An opaque `boxColor` background for the box being written, so a capture's pixels show the
    /// box's width.
    static func paintBox(on wire: NativeTestWire) {
      wire.u8(NativeSwiftWireOpcode.modifierBackground).int(0).int(0).int(0).int(0)
      for channel in boxColor { wire.float(channel) }
      wire.int(0)
    }

    /// The RPN word of the float operator `operation`.
    private static func math(_ operation: Int) -> Int {
      NativeTestDocuments.FloatWord.raw(NativeSwiftFloatExpression.operatorWord(operation)).bits
    }

    /// The RPN word of the number `number`.
    private static func literal(_ number: Float) -> Int {
      NativeTestDocuments.FloatWord.literal(number).bits
    }

    /// The width expression in AndroidX's RPN words.
    private static func expression(_ geometry: Geometry) -> [Int] {
      typealias Math = NativeSwiftFloatOperator
      let measured = NativeTestWire.reference(measuredWidthID)
      return switch geometry {
      case .settles(let passes):
        [
          measured, literal(settlingStep(passes)), math(Math.add), literal(limit), math(Math.min),
        ]
      case .alternation: [literal(alternationTotal), measured, math(Math.sub)]
      case .threePassCycle:
        [
          measured, literal(Float(threePassPeriod) * step), math(Math.mod), literal(step),
          math(Math.add),
        ]
      case .growthWithoutLimit: [measured, literal(step), math(Math.add)]
      case .twiceThePlayerWidth: [measured, literal(2), math(Math.mul)]
      }
    }
  }

  /// A text and, below it, a painted box whose width the document reads from the text's measured width.
  enum TextSizedBoxDocument {
    static let textID = 20
    /// The box `RefinementHost` and `RealDisplayHost` callers watch, as in `BoundGeometryDocument`.
    static let boxID = BoundGeometryDocument.boxID

    private static let text = "Settled"
    private static let textStringID = 60
    private static let measuredTextWidthID = 41
    private static let columnID = 30
    private static let columnContentID = 31

    static func data() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      let size = BoundGeometryDocument.documentSize
      wire.header(width: size.width, height: size.height)
      wire.u8(Op.dataText).int(textStringID).utf8(text)
      wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width).int(textID)
        .int(measuredTextWidthID)
      wire.beginRoot()
      wire.u8(Op.layoutColumn).int(columnID).int(0)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.layoutContent).int(columnContentID)
      wire.text(id: textID, reading: textStringID)
      wire.u8(Op.layoutBox).int(boxID).int(NativeTestWire.noAnimationID).int(1).int(1)
        .u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(NativeTestWire.reference(measuredTextWidthID))
        .u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact)
        .float(BoundGeometryDocument.boxHeight)
      BoundGeometryDocument.paintBox(on: wire)
      // Closes the box, the column's content, the column and the root.
      wire.end(4)
      return wire.data
    }
  }
#endif
