import Foundation

@testable import RcNativePlayerCore

/// A document with a float that a host writes, and one thing that follows that float. The document
/// shows only that thing, so a snapshot that differs shows that it changed.
struct FloatWriteUndoDocument {
  enum VisibilityAnimation: Sendable {
    case none, fade, custom
  }

  enum Reader: Sendable {
    case float, integerView, floatExpression, integerExpression, text, color, tween, spring
    case visibility(VisibilityAnimation)
    /// The float is the id of the seconds that the player counts.
    case systemClock
    /// The float is the output of a time attribute.
    case timeAttribute
    /// The float is the position of a scroll that settles on even notches.
    case scroll
    /// The float is not read; a tween follows the measured width of a box.
    case measuredWidth
    /// The float is not read; the measured travel of a scroll is.
    case scrollMaximum
    /// The float is not read; a marquee runs from the first instant shown.
    case marquee
    /// The float is not read; a time attribute counts from the load.
    case secondsFromLoad
  }

  private typealias Op = NativeSwiftWireOpcode

  static let floatName = "target"
  static let textName = "label"
  static let boxSide: Float = 20
  static let measuredBoxID = 5
  static let scrolledRowID = 6
  /// Four pages of 100, on one of which the scroll settles.
  static let scrollMeasurement = scrollMeasurement(contentWidth: 400)
  private static let red: UInt32 = 0xffff_0000
  private static let blue: UInt32 = 0xff00_00ff
  private static let pageCount: Float = 4

  static let floatID = 50
  private static let shownID = 51
  private static let redID = 52
  private static let blueID = 53
  private static let instantID = 54
  private static let scrollMaximumID = 55
  private static let scrollContentID = 56
  private static let limitedSizeID = 57
  private static let limitedTextID = 58
  private static let limitedLayoutID = 7
  private static let functionID = 59
  private static let functionProgressID = 60
  private static let changedBoxID = 8
  private static let measuredWidthID = 61
  private static let otherPositionID = 62

  let reader: Reader
  let refused: Float
  let limit: FloatWriteUndoScenario.Limit

  /// The layout of a row of one page of 100.
  static func scrollMeasurement(contentWidth: Float) -> NativeSwiftScrollMeasurement {
    NativeSwiftScrollMeasurement(
      hostDimension: 100, contentDimension: contentWidth, maxScrollPosition: nil)
  }

  /// The id that the host's name stands for.
  private var namedID: Int {
    if case .systemClock = reader {
      NativeSwiftSystemVariables.continuousSeconds
    } else {
      Self.floatID
    }
  }

  var encoded: Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      writeFloat(in: document)
      document.namedVariable(
        id: namedID, type: NativeSwiftNamedVariableType.float, name: Self.floatName)
      writeDeclarations(in: document)
      if limit != .none { writeLimitedSize(in: document) }
      document.root { root in
        if limit == .beforeTheReaders { writeLimitedText(in: root) }
        writeReader(in: root)
        if limit == .afterTheReaders { writeLimitedText(in: root) }
      }
    }
  }

  private func writeFloat(in document: Writer) {
    switch reader {
    case .systemClock: break
    case .timeAttribute: document.writeSecondsFromLoad(Self.floatID, instantID: Self.instantID)
    case .visibility: document.floatConstant(Self.floatID, Float(NativeSwiftVisibility.visible))
    default: document.floatConstant(Self.floatID, 0)
    }
  }

  private func writeDeclarations(in document: Writer) {
    switch reader {
    case .floatExpression:
      document.floatExpression(Self.shownID, [.variable(Self.floatID), .literal(2), .multiply])
    case .integerExpression:
      document.integerExpression(Self.shownID, [.variable(Self.floatID), .literal(1), .add])
    case .text:
      document.textFromFloat(Self.shownID, .variable(Self.floatID))
      document.namedVariable(
        id: Self.shownID, type: NativeSwiftNamedVariableType.string, name: Self.textName)
    case .color:
      document.colorConstant(Self.redID, Self.red)
      document.colorConstant(Self.blueID, Self.blue)
      document.u8(Op.colorExpressions).int(Self.shownID)
        .int(NativeSwiftColorExpressionMode.idIDInterpolate).int(Self.redID).int(Self.blueID)
        .int(Writer.nanReference(Self.floatID))
    case .tween: document.tween(Self.shownID, to: Self.floatID)
    case .spring: document.spring(Self.shownID, to: Self.floatID)
    case .visibility(.custom):
      document.progressFunction(Self.functionID, progressID: Self.functionProgressID)
    case .scroll:
      document.floatConstant(Self.scrollMaximumID, 0)
      document.floatConstant(Self.scrollContentID, 0)
    case .scrollMaximum:
      document.floatConstant(Self.otherPositionID, 0)
      document.floatConstant(Self.scrollMaximumID, 0)
      document.floatConstant(Self.scrollContentID, 0)
    case .measuredWidth:
      document.componentWidth(of: Self.measuredBoxID, into: Self.measuredWidthID)
      document.tween(Self.shownID, to: Self.measuredWidthID)
    case .marquee: document.text(id: Self.shownID, "marquee")
    case .secondsFromLoad:
      document.writeSecondsFromLoad(Self.shownID, instantID: Self.instantID)
    case .float, .integerView, .visibility, .systemClock, .timeAttribute: break
    }
  }

  private func writeReader(in root: Writer) {
    switch reader {
    case .float, .systemClock, .timeAttribute: root.drawRect(widthFrom: namedID)
    case .floatExpression, .integerExpression, .tween, .spring, .secondsFromLoad:
      root.drawRect(widthFrom: Self.shownID)
    case .integerView: root.threeStates(index: Self.floatID)
    case .text: root.drawText(Self.shownID)
    case .color:
      root.paintColor(Self.shownID)
      root.drawRect(left: .literal(0), top: .literal(0), right: .literal(Self.boxSide))
    case .visibility(let animation):
      root.box(componentID: Self.changedBoxID) { box in
        box.width(.literal(Self.boxSide))
        box.height(.literal(Self.boxSide))
        box.u8(Op.modifierVisibility).int(Self.floatID)
        box.visibilityAnimation(animation, functionID: Self.functionID)
      }
    case .scroll:
      root.pagedRow(
        Self.scrolledRowID, positionID: Self.floatID, maximumID: Self.scrollMaximumID,
        contentID: Self.scrollContentID, pageCount: Self.pageCount)
    case .scrollMaximum:
      root.pagedRow(
        Self.scrolledRowID, positionID: Self.otherPositionID, maximumID: Self.scrollMaximumID,
        contentID: Self.scrollContentID, pageCount: Self.pageCount)
      root.canvas(componentID: Self.changedBoxID) { $0.drawRect(widthFrom: Self.scrollMaximumID) }
    case .measuredWidth:
      root.box(componentID: Self.measuredBoxID)
      root.drawRect(widthFrom: Self.shownID)
    case .marquee:
      root.box(componentID: Self.changedBoxID) { box in
        box.marquee()
        box.drawText(Self.shownID)
      }
    }
  }

  /// The size is 0, which a text refuses, for the refused value and at least a small one for others.
  private func writeLimitedSize(in document: Writer) {
    let distance: [FloatWord] = [.variable(namedID), .literal(refused), .subtract]
    let largestSize: Float = 1
    document.floatExpression(
      Self.limitedSizeID,
      distance + distance + [
        .multiply, .literal(largestSize), .operation(NativeSwiftFloatOperator.min),
      ])
    document.text(id: Self.limitedTextID, "limited")
  }

  private func writeLimitedText(in root: Writer) {
    root.textLayout(
      id: Self.limitedLayoutID, textID: Self.limitedTextID, color: 0xff00_0000,
      sizeWord: Writer.nanReference(Self.limitedSizeID))
  }
}
