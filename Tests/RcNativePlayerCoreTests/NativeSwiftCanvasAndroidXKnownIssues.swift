import Testing

/// Cells that already differ from AndroidX at the PR base b4fe3bfb, by cause, each fixed in
/// its own PR (tracked separately); a listed cell that starts to match fails the suite.
enum CanvasAndroidXKnownIssues {
  enum Group: CaseIterable {
    /// A function body called from a canvas is refused.
    case functionBodyRefused
    /// The first frame draws before AndroidX's extra passes.
    case firstFrameNeedsMorePasses
    /// A host write or RUN_ACTION does not keep the id overridden.
    case hostOrActionOverrideKeepsValue
    /// A click action or a conditional reads another number.
    case clickActionAndConditionReads
    /// A resize does not re-apply the steps that read the box's size before the paint.
    case resizeReappliesSizeReaders

    var reason: Comment {
      switch self {
      case .functionBodyRefused:
        "pre-existing: a function body called from a canvas is refused; tracked separately"
      case .firstFrameNeedsMorePasses:
        "pre-existing: AndroidX runs more passes before the first draw; tracked separately"
      case .hostOrActionOverrideKeepsValue:
        "pre-existing: AndroidX keeps a host or RUN_ACTION override; tracked separately"
      case .clickActionAndConditionReads:
        "pre-existing: a click action or a condition reads another number; tracked separately"
      case .resizeReappliesSizeReaders:
        "pre-existing: AndroidX re-applies size readers before the paint; tracked separately"
      }
    }

    /// The cells of this group.
    var cellNames: Set<String> {
      switch self {
      case .functionBodyRefused:
        [
          "functionBody-cycle-none-clickActionReads",
          "functionBody-cycle-none-conditionAfter",
          "functionBody-cycle-none-drawAfter",
          "functionBody-cycle-none-drawBefore",
          "functionBody-cycle-none-matrixProductAfter",
          "functionBody-cycle-none-matrixProductBefore",
          "functionBody-cycle-none-paintDataAfter",
          "functionBody-cycle-none-paintDataBefore",
          "functionBody-cycle-none-stepAfter",
          "functionBody-cycle-none-stepBefore",
          "functionBody-forwardChain-none-clickActionReads",
          "functionBody-forwardChain-none-conditionAfter",
          "functionBody-forwardChain-none-drawAfter",
          "functionBody-forwardChain-none-drawBefore",
          "functionBody-forwardChain-none-matrixProductAfter",
          "functionBody-forwardChain-none-matrixProductBefore",
          "functionBody-forwardChain-none-paintDataAfter",
          "functionBody-forwardChain-none-paintDataBefore",
          "functionBody-forwardChain-none-stepAfter",
          "functionBody-forwardChain-none-stepBefore",
          "functionBody-imageAttribute-none-clickActionReads",
          "functionBody-imageAttribute-none-conditionAfter",
          "functionBody-imageAttribute-none-drawAfter",
          "functionBody-imageAttribute-none-drawBefore",
          "functionBody-imageAttribute-none-matrixProductAfter",
          "functionBody-imageAttribute-none-matrixProductBefore",
          "functionBody-imageAttribute-none-paintDataAfter",
          "functionBody-imageAttribute-none-paintDataBefore",
          "functionBody-imageAttribute-none-stepAfter",
          "functionBody-imageAttribute-none-stepBefore",
          "functionBody-matrixProduct-none-clickActionReads",
          "functionBody-matrixProduct-none-conditionAfter",
          "functionBody-matrixProduct-none-drawAfter",
          "functionBody-matrixProduct-none-drawBefore",
          "functionBody-matrixProduct-none-matrixProductAfter",
          "functionBody-matrixProduct-none-matrixProductBefore",
          "functionBody-matrixProduct-none-paintDataAfter",
          "functionBody-matrixProduct-none-paintDataBefore",
          "functionBody-matrixProduct-none-stepAfter",
          "functionBody-matrixProduct-none-stepBefore",
          "functionBody-plainStep-clickAction-drawAfter",
          "functionBody-plainStep-earlierStep-drawAfter",
          "functionBody-plainStep-hostWrite-drawAfter",
          "functionBody-plainStep-laterStep-drawAfter",
          "functionBody-plainStep-none-clickActionReads",
          "functionBody-plainStep-none-conditionAfter",
          "functionBody-plainStep-none-drawAfter",
          "functionBody-plainStep-none-drawBefore",
          "functionBody-plainStep-none-matrixProductAfter",
          "functionBody-plainStep-none-matrixProductBefore",
          "functionBody-plainStep-none-paintDataAfter",
          "functionBody-plainStep-none-paintDataBefore",
          "functionBody-plainStep-none-stepAfter",
          "functionBody-plainStep-none-stepBefore",
          "functionBody-plainStep-runActionEachFrame-drawAfter",
          "functionBody-plainStep-stepReadingUnsetID-drawAfter",
          "functionBody-selfCounter-none-clickActionReads",
          "functionBody-selfCounter-none-conditionAfter",
          "functionBody-selfCounter-none-drawAfter",
          "functionBody-selfCounter-none-drawBefore",
          "functionBody-selfCounter-none-matrixProductAfter",
          "functionBody-selfCounter-none-matrixProductBefore",
          "functionBody-selfCounter-none-paintDataAfter",
          "functionBody-selfCounter-none-paintDataBefore",
          "functionBody-selfCounter-none-stepAfter",
          "functionBody-selfCounter-none-stepBefore",
        ]
      case .firstFrameNeedsMorePasses:
        [
          "canvasInLayout-cycle-clickAction-conditionAfter",
          "canvasInLayout-cycle-earlierStep-conditionAfter",
          "canvasInLayout-cycle-hostWrite-conditionAfter",
          "canvasInLayout-cycle-hostWrite-drawAfter",
          "canvasInLayout-cycle-hostWrite-matrixProductAfter",
          "canvasInLayout-cycle-hostWrite-matrixProductBefore",
          "canvasInLayout-cycle-hostWrite-paintDataAfter",
          "canvasInLayout-cycle-hostWrite-stepAfter",
          "canvasInLayout-cycle-hostWrite-stepBefore",
          "canvasInLayout-cycle-laterStep-conditionAfter",
          "canvasInLayout-cycle-laterStep-drawBefore",
          "canvasInLayout-cycle-laterStep-matrixProductBefore",
          "canvasInLayout-cycle-laterStep-paintDataBefore",
          "canvasInLayout-cycle-laterStep-stepBefore",
          "canvasInLayout-cycle-none-conditionAfter",
          "canvasInLayout-cycle-stepReadingUnsetID-conditionAfter",
          "canvasInLayout-forwardChain-clickAction-conditionAfter",
          "canvasInLayout-forwardChain-earlierStep-conditionAfter",
          "canvasInLayout-forwardChain-hostWrite-conditionAfter",
          "canvasInLayout-forwardChain-hostWrite-drawAfter",
          "canvasInLayout-forwardChain-hostWrite-matrixProductAfter",
          "canvasInLayout-forwardChain-hostWrite-matrixProductBefore",
          "canvasInLayout-forwardChain-hostWrite-paintDataAfter",
          "canvasInLayout-forwardChain-hostWrite-stepAfter",
          "canvasInLayout-forwardChain-hostWrite-stepBefore",
          "canvasInLayout-forwardChain-laterStep-conditionAfter",
          "canvasInLayout-forwardChain-laterStep-drawBefore",
          "canvasInLayout-forwardChain-laterStep-matrixProductBefore",
          "canvasInLayout-forwardChain-laterStep-paintDataBefore",
          "canvasInLayout-forwardChain-laterStep-stepBefore",
          "canvasInLayout-forwardChain-none-conditionAfter",
          "canvasInLayout-forwardChain-stepReadingUnsetID-conditionAfter",
          "canvasInLayout-imageAttribute-clickAction-drawBefore",
          "canvasInLayout-imageAttribute-clickAction-matrixProductBefore",
          "canvasInLayout-imageAttribute-clickAction-paintDataBefore",
          "canvasInLayout-imageAttribute-clickAction-stepBefore",
          "canvasInLayout-imageAttribute-hostWrite-drawBefore",
          "canvasInLayout-imageAttribute-hostWrite-matrixProductBefore",
          "canvasInLayout-imageAttribute-hostWrite-paintDataBefore",
          "canvasInLayout-imageAttribute-hostWrite-stepBefore",
          "canvasInLayout-imageAttribute-none-drawBefore",
          "canvasInLayout-imageAttribute-none-matrixProductBefore",
          "canvasInLayout-imageAttribute-none-paintDataBefore",
          "canvasInLayout-imageAttribute-none-stepBefore",
          "canvasInLayout-matrixProduct-clickAction-drawBefore",
          "canvasInLayout-matrixProduct-clickAction-matrixProductBefore",
          "canvasInLayout-matrixProduct-clickAction-paintDataBefore",
          "canvasInLayout-matrixProduct-clickAction-stepBefore",
          "canvasInLayout-matrixProduct-hostWrite-drawBefore",
          "canvasInLayout-matrixProduct-hostWrite-matrixProductBefore",
          "canvasInLayout-matrixProduct-hostWrite-paintDataBefore",
          "canvasInLayout-matrixProduct-hostWrite-stepBefore",
          "canvasInLayout-matrixProduct-none-drawBefore",
          "canvasInLayout-matrixProduct-none-matrixProductBefore",
          "canvasInLayout-matrixProduct-none-paintDataBefore",
          "canvasInLayout-matrixProduct-none-stepBefore",
          "canvasInLayout-plainStep-hostWrite-matrixProductBefore",
          "canvasInLayout-plainStep-hostWrite-stepBefore",
          "canvasInLayout-plainStep-laterStep-drawBefore",
          "canvasInLayout-plainStep-laterStep-matrixProductBefore",
          "canvasInLayout-plainStep-laterStep-paintDataBefore",
          "canvasInLayout-plainStep-laterStep-stepBefore",
          "canvasInLayout-selfCounter-earlierStep-conditionAfter",
          "canvasInLayout-selfCounter-hostWrite-drawAfter",
          "canvasInLayout-selfCounter-hostWrite-matrixProductAfter",
          "canvasInLayout-selfCounter-hostWrite-matrixProductBefore",
          "canvasInLayout-selfCounter-hostWrite-paintDataAfter",
          "canvasInLayout-selfCounter-hostWrite-stepAfter",
          "canvasInLayout-selfCounter-hostWrite-stepBefore",
          "canvasInLayout-selfCounter-laterStep-conditionAfter",
          "canvasInLayout-selfCounter-laterStep-drawAfter",
          "canvasInLayout-selfCounter-laterStep-drawBefore",
          "canvasInLayout-selfCounter-laterStep-matrixProductAfter",
          "canvasInLayout-selfCounter-laterStep-matrixProductBefore",
          "canvasInLayout-selfCounter-laterStep-paintDataAfter",
          "canvasInLayout-selfCounter-laterStep-paintDataBefore",
          "canvasInLayout-selfCounter-laterStep-stepAfter",
          "canvasInLayout-selfCounter-laterStep-stepBefore",
          "canvasInLayout-selfCounter-stepReadingUnsetID-conditionAfter",
          "drawingAtRoot-cycle-none-conditionAfter",
          "drawingAtRoot-forwardChain-none-drawAfter",
          "drawingAtRoot-forwardChain-none-drawBefore",
          "drawingAtRoot-forwardChain-none-paintDataAfter",
          "drawingAtRoot-forwardChain-none-stepAfter",
          "drawingAtRoot-forwardChain-none-stepBefore",
        ]
      case .hostOrActionOverrideKeepsValue:
        [
          "canvasInLayout-cycle-hostWrite-drawBefore",
          "canvasInLayout-cycle-hostWrite-paintDataBefore",
          "canvasInLayout-cycle-runActionEachFrame-conditionAfter",
          "canvasInLayout-forwardChain-hostWrite-drawBefore",
          "canvasInLayout-forwardChain-hostWrite-paintDataBefore",
          "canvasInLayout-forwardChain-runActionEachFrame-conditionAfter",
          "canvasInLayout-imageAttribute-hostWrite-drawAfter",
          "canvasInLayout-imageAttribute-hostWrite-matrixProductAfter",
          "canvasInLayout-imageAttribute-hostWrite-paintDataAfter",
          "canvasInLayout-imageAttribute-hostWrite-stepAfter",
          "canvasInLayout-imageAttribute-runActionEachFrame-clickActionReads",
          "canvasInLayout-imageAttribute-runActionEachFrame-drawAfter",
          "canvasInLayout-imageAttribute-runActionEachFrame-matrixProductAfter",
          "canvasInLayout-imageAttribute-runActionEachFrame-paintDataAfter",
          "canvasInLayout-imageAttribute-runActionEachFrame-stepAfter",
          "canvasInLayout-matrixProduct-hostWrite-conditionAfter",
          "canvasInLayout-matrixProduct-hostWrite-drawAfter",
          "canvasInLayout-matrixProduct-hostWrite-matrixProductAfter",
          "canvasInLayout-matrixProduct-hostWrite-paintDataAfter",
          "canvasInLayout-matrixProduct-hostWrite-stepAfter",
          "canvasInLayout-matrixProduct-runActionEachFrame-clickActionReads",
          "canvasInLayout-matrixProduct-runActionEachFrame-conditionAfter",
          "canvasInLayout-matrixProduct-runActionEachFrame-drawAfter",
          "canvasInLayout-matrixProduct-runActionEachFrame-matrixProductAfter",
          "canvasInLayout-matrixProduct-runActionEachFrame-paintDataAfter",
          "canvasInLayout-matrixProduct-runActionEachFrame-stepAfter",
          "canvasInLayout-plainStep-hostWrite-conditionAfter",
          "canvasInLayout-plainStep-hostWrite-drawAfter",
          "canvasInLayout-plainStep-hostWrite-drawBefore",
          "canvasInLayout-plainStep-hostWrite-matrixProductAfter",
          "canvasInLayout-plainStep-hostWrite-paintDataAfter",
          "canvasInLayout-plainStep-hostWrite-paintDataBefore",
          "canvasInLayout-plainStep-hostWrite-stepAfter",
          "canvasInLayout-plainStep-runActionEachFrame-conditionAfter",
          "canvasInLayout-selfCounter-hostWrite-conditionAfter",
          "canvasInLayout-selfCounter-hostWrite-drawBefore",
          "canvasInLayout-selfCounter-hostWrite-paintDataBefore",
          "canvasInLayout-selfCounter-runActionEachFrame-conditionAfter",
          "drawingAtRoot-plainStep-hostWrite-drawAfter",
          "drawingAtRoot-plainStep-runActionEachFrame-drawAfter",
        ]
      case .clickActionAndConditionReads:
        [
          "canvasInLayout-cycle-earlierStep-clickActionReads",
          "canvasInLayout-cycle-none-clickActionReads",
          "canvasInLayout-cycle-stepReadingUnsetID-clickActionReads",
          "canvasInLayout-forwardChain-earlierStep-clickActionReads",
          "canvasInLayout-forwardChain-none-clickActionReads",
          "canvasInLayout-forwardChain-stepReadingUnsetID-clickActionReads",
          "canvasInLayout-imageAttribute-clickAction-drawAfter",
          "canvasInLayout-imageAttribute-clickAction-matrixProductAfter",
          "canvasInLayout-imageAttribute-clickAction-paintDataAfter",
          "canvasInLayout-imageAttribute-clickAction-stepAfter",
          "canvasInLayout-matrixProduct-clickAction-conditionAfter",
          "canvasInLayout-matrixProduct-clickAction-drawAfter",
          "canvasInLayout-matrixProduct-clickAction-matrixProductAfter",
          "canvasInLayout-matrixProduct-clickAction-paintDataAfter",
          "canvasInLayout-matrixProduct-clickAction-stepAfter",
          "canvasInLayout-matrixProduct-earlierStep-clickActionReads",
          "canvasInLayout-matrixProduct-none-clickActionReads",
          "canvasInLayout-matrixProduct-stepReadingUnsetID-clickActionReads",
          "canvasInLayout-plainStep-clickAction-conditionAfter",
          "canvasInLayout-plainStep-earlierStep-clickActionReads",
          "canvasInLayout-plainStep-none-clickActionReads",
          "canvasInLayout-plainStep-stepReadingUnsetID-clickActionReads",
          "canvasInLayout-selfCounter-clickAction-conditionAfter",
          "canvasInLayout-selfCounter-none-clickActionReads",
        ]
      case .resizeReappliesSizeReaders:
        [
          "canvasInLayout-matrixProduct-laterStep-drawBefore",
          "canvasInLayout-matrixProduct-laterStep-matrixProductBefore",
          "canvasInLayout-matrixProduct-laterStep-paintDataBefore",
          "canvasInLayout-matrixProduct-laterStep-stepBefore",
        ]
      }
    }
  }

  static let cellNames = Set(Group.allCases.flatMap(\.cellNames))

  static func group(of cellName: String) -> Group? {
    Group.allCases.first { $0.cellNames.contains(cellName) }
  }
}
