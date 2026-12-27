#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  extension HiddenItemDocument {
    static func mergingGroupData(_ testCase: HiddenItemCase, _ group: MergingGroup) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeMergingGroup(group)
      return document.wire.data
    }

    private func writeMergingGroup(_ group: MergingGroup) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.invisibility).int(NativeSwiftVisibility.invisible)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.group)
      // A button is listed even when it has nothing to say.
      mergeSemantics(role: WireRole.none)
      beginContent(HiddenLabelIDs.group)
      switch group {
      case .labelAfterSilentChildren:
        silentChildren()
        item(
          HiddenLabelIDs.lastChild, HiddenLabelTexts.last, side: HiddenLabelSides.item, role: .none)
      case .nothingSaid: silentChildren()
      case .childHasState: unlabelledChild(hasState: true)
      case .childIsDisabled: unlabelledChild(isEnabled: false)
      case .childIsClickable: unlabelledChild(clickable: true)
      case .childrenAreClickable:
        unlabelledChild(clickable: true)
        unlabelledChild(HiddenLabelIDs.secondAction, clickable: true)
      case .firstClickableChildIsRaised:
        unlabelledChild(clickable: true, zIndex: 1)
        unlabelledChild(HiddenLabelIDs.secondAction, clickable: true)
      }
      wire.end(2)
      wire.end()
    }

    /// A merging group without a role of its own around overlapping children.
    static func mergingGroupData(_ testCase: HiddenItemCase, of children: [GroupChild]) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeMergingGroup(of: children)
      return document.wire.data
    }

    private func writeMergingGroup(of children: [GroupChild]) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.childVisibility).int(NativeSwiftVisibility.visible)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.group)
      mergeSemantics(role: WireRole.none)
      beginContent(HiddenLabelIDs.group)
      children.forEach(groupChild)
      wire.end(2)
      wire.end()
    }

    private func groupChild(_ child: GroupChild) {
      beginBox(child.componentID)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      wire.u8(Op.modifierZindex).float(child.zIndex)
      if child.visibilityAfterTap != nil {
        wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.childVisibility)
      }
      if child.hasSemantics {
        semantics(
          label: child.label, role: child.role, mode: child.mode, clickable: child.action != nil,
          hasState: child.isDisabledAndStateful, isEnabled: !child.isDisabledAndStateful)
      }
      if let action = child.action {
        wire.u8(Op.modifierClick)
        switch action {
        case .id(let actionID): wire.u8(Op.hostAction).int(actionID)
        case .named(let name): namedHostAction(name)
        }
        if let visibility = child.visibilityAfterTap {
          wire.u8(Op.valueIntegerChangeAction).int(HiddenLabelIDs.childVisibility).int(visibility)
        }
        wire.end()
      }
      beginContent(child.componentID)
      child.children.forEach(groupChild)
      wire.end(2)
    }

    /// A host action without a value, named by one of the document's texts.
    private func namedHostAction(_ name: String) {
      let noValueID = 0
      wire.u8(Op.hostNamedAction).int(HiddenLabelTexts.dataIDs[name] ?? noValueID)
        .int(NativeSwiftHostActionValueType.none).int(noValueID)
    }

    private func silentChildren() {
      item(
        HiddenLabelIDs.blankChild, HiddenLabelTexts.blank, side: HiddenLabelSides.item, role: .none)

      beginBox(HiddenLabelIDs.invisibleChild)
      wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.invisibility)
      semantics(
        label: HiddenLabelTexts.invisible, role: .none, mode: NativeSwiftAccessibilityMode.set,
        clickable: false)
      beginContent(HiddenLabelIDs.invisibleChild)
      wire.end(2)

      beginBox(HiddenLabelIDs.clearingChild)
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.clearAndSet, clickable: false)
      beginContent(HiddenLabelIDs.clearingChild)
      item(
        HiddenLabelIDs.clearedChild, HiddenLabelTexts.cleared, side: HiddenLabelSides.item,
        role: .none)
      wire.end(2)
    }

    private func unlabelledChild(
      _ id: Int = HiddenLabelIDs.lastChild, hasState: Bool = false, isEnabled: Bool = true,
      clickable: Bool = false, zIndex: Float? = nil
    ) {
      beginBox(id)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      if let zIndex { wire.u8(Op.modifierZindex).float(zIndex) }
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: hasState, isEnabled: isEnabled)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
      wire.end(2)
    }
  }

  /// A component inside a merging group, all of them at the group's top left corner.
  struct GroupChild {
    /// The host action that a tap runs. A replayed click reports only the named ones.
    enum HostAction {
      case id(Int)
      /// Named by one of the document's texts.
      case named(String)
    }

    let componentID: Int
    var label: String?
    var role = WireRole.none
    var mode = NativeSwiftAccessibilityMode.set
    var zIndex: Float = 0
    /// Without one it takes no tap.
    var action: HostAction?
    /// The `NativeSwiftVisibility` that its own tap gives it.
    var visibilityAfterTap: Int?
    /// False for a component without a semantics operation.
    var hasSemantics = true
    var isDisabledAndStateful = false
    var children: [GroupChild] = []

    /// A button whose tap runs the host action with its own id.
    static func button(_ componentID: Int, zIndex: Float = 0) -> GroupChild {
      GroupChild(
        componentID: componentID, role: .button, zIndex: zIndex, action: .id(componentID))
    }
  }
#endif
