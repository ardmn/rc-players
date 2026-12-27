import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
#endif

@Suite struct NativeAccessibilityPolicyTests {
  @Test func accessibilityPolicy() {
    let roleKinds: [NativeAccessibilityElementKind] = [
      .button, .checkbox, .toggle, .radioButton, .tab, .image, .dropdownList, .picker,
      .carousel, .generic,
    ]
    let resolvedKinds = (0...9).map { role in
      NativeAccessibilityState(
        role: NativeAccessibilityRole(rawValue: role), stateDescription: nil,
        isEnabled: true, isClickable: false
      ).elementKind
    }
    #expect(resolvedKinds == roleKinds)

    let merged = NativeAccessibilityDescriptor(
      mode: .merge,
      contentDescription: "Wi-Fi",
      text: "Wi-Fi",
      state: NativeAccessibilityState(
        role: .toggle, stateDescription: "Connected", isEnabled: true, isClickable: true))
    #expect(merged.state.elementKind == .toggle)
    #expect(merged.hidesDescendants)
    #expect(merged.resolvedLabel(descendantLabels: ["Network", "Network"]) == "Wi-Fi, Network")
    let child = descriptor(
      .button, label: "Open", state: "Expanded", clickable: true)
    let mergedChild = mergedState(of: merged, and: child)
    #expect(mergedChild?.role == .toggle)
    #expect(mergedChild?.isClickable == true)
    #expect(mergedChild?.stateDescription == "Connected")

    let rolelessMerge = mergedState(of: descriptor(nil, mode: .merge), and: child)
    #expect(rolelessMerge?.elementKind == .button)
    #expect(rolelessMerge?.stateDescription == "Expanded")

    let unknownRoleMerge = mergedState(
      of: descriptor(.unknown, mode: .merge),
      and: descriptor(.button, label: "Open", clickable: true))
    #expect(unknownRoleMerge?.role == .button)
    #expect(unknownRoleMerge?.elementKind == .button)

    let cleared = NativeAccessibilityDescriptor(
      mode: .clearAndSet,
      contentDescription: "Runner",
      text: nil,
      state: NativeAccessibilityState(
        role: .image, stateDescription: nil, isEnabled: false, isClickable: false))
    #expect(cleared.state.elementKind == .image)
    #expect(cleared.resolvedLabel(descendantLabels: ["hidden"]) == "Runner")

    let inferredButton = NativeAccessibilityDescriptor(
      mode: .set,
      contentDescription: nil,
      text: nil,
      state: NativeAccessibilityState(
        role: nil, stateDescription: nil, isEnabled: true, isClickable: true))
    #expect(inferredButton.state.elementKind == .button)
    #expect(inferredButton.hidesDescendants)
    #expect(
      inferredButton.resolvedLabel(descendantLabels: ["Morning run", "5.2 km · 28 min"])
        == "Morning run, 5.2 km · 28 min")
  }

  /// The state that a merging element `own` with the one child announces.
  private func mergedState(
    of own: NativeAccessibilityDescriptor, and child: NativeAccessibilityDescriptor
  ) -> NativeAccessibilityState? {
    TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: own,
      semanticChildren: [TestSemanticNode(semanticComponentID: 2, semanticDescriptor: child)]
    ).semanticBehavior?.state
  }
}

/// A node for exercising the shared semantic resolution without a decoded document.
private struct TestSemanticNode: NativeAccessibilityNode {
  var semanticComponentID: Int
  var semanticDescriptor: NativeAccessibilityDescriptor?
  var semanticLocalLabels: [String] = []
  var semanticClickActionTypes: [NativeSwiftGestureKind] = []
  var isSemanticallyVisible = true
  var semanticZIndex: Float = 0
  var semanticChildren: [TestSemanticNode] = []
}

private func descriptor(
  _ role: NativeAccessibilityRole?,
  mode: NativeAccessibilityMode = .set,
  label: String? = nil,
  state: String? = nil,
  enabled: Bool = true,
  clickable: Bool = false
) -> NativeAccessibilityDescriptor {
  NativeAccessibilityDescriptor(
    mode: mode, contentDescription: label, text: nil,
    state: NativeAccessibilityState(
      role: role, stateDescription: state, isEnabled: enabled, isClickable: clickable))
}

@Suite struct NativeAccessibilityNodeTests {
  @Test func mergingNodeTakesItsDescendantsRoleLabelAndAction() {
    let row = TestSemanticNode(
      semanticComponentID: 1,
      semanticDescriptor: descriptor(nil, mode: .merge),
      semanticChildren: [
        TestSemanticNode(
          semanticComponentID: 2,
          semanticDescriptor: descriptor(.button, label: "Open", clickable: true),
          semanticClickActionTypes: [.tap]),
        TestSemanticNode(semanticComponentID: 3, semanticLocalLabels: ["Settings"]),
        TestSemanticNode(
          semanticComponentID: 4, semanticLocalLabels: ["Hidden"], isSemanticallyVisible: false),
      ])
    let behavior = row.semanticBehavior
    #expect(behavior?.state.elementKind == .button)
    #expect(row.semanticDescriptor?.hidesDescendants == true)
    #expect(behavior?.componentID == 2)
    #expect(behavior?.clickActionTypes == [NativeSwiftGestureKind.tap])
    #expect(behavior?.acceptsPointerAction == false)
    #expect(behavior?.activatesTap == true)
    #expect(row.resolvedSemanticLabel == "Open, Settings")
  }

  /// AndroidX `Component.onClick` asks the children from the last one.
  @Test func mergingNodeRunsTheActionOfItsLastClickableDescendant() {
    let clickableChildren = [2, 3].map { componentID in
      TestSemanticNode(
        semanticComponentID: componentID,
        semanticDescriptor: descriptor(.button, clickable: true),
        semanticClickActionTypes: [.tap])
    }
    let silentChild = TestSemanticNode(semanticComponentID: 4)
    let row = TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: descriptor(nil, mode: .merge),
      semanticChildren: clickableChildren + [silentChild])

    #expect(row.semanticBehavior?.componentID == 3)
  }

  /// AndroidX `MultiClickModifier.onClick` answers a click only when its own type is the single click.
  @Test(arguments: [NativeSwiftGestureKind.longPress, .doubleTap, .touchDown], [true, false])
  func mergingNodePassesOverADescendantThatTakesNoTap(
    otherGesture: NativeSwiftGestureKind, tapComesFirst: Bool
  ) {
    let tapped = TestSemanticNode(
      semanticComponentID: 2, semanticDescriptor: descriptor(.button, clickable: true),
      semanticClickActionTypes: [.tap])
    let held = TestSemanticNode(
      semanticComponentID: 3, semanticDescriptor: descriptor(.button, clickable: true),
      semanticClickActionTypes: [otherGesture])
    let row = TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: descriptor(nil, mode: .merge),
      semanticChildren: tapComesFirst ? [tapped, held] : [held, tapped])

    #expect(row.semanticBehavior?.componentID == 2)
    #expect(row.semanticBehavior?.activatesTap == true)
  }

  @Test func clearAndSetHidesDescendantLabels() {
    let image = TestSemanticNode(
      semanticComponentID: 1,
      semanticDescriptor: descriptor(.image, mode: .clearAndSet, label: "Runner"),
      semanticChildren: [TestSemanticNode(semanticComponentID: 2, semanticLocalLabels: ["x"])])
    #expect(image.resolvedSemanticLabel == "Runner")
    #expect(image.effectiveSemanticLabels == ["Runner"])
    #expect(image.semanticBehavior?.activatesTap == false)
  }

  @Test func disabledNodeDoesNotActivate() {
    let button = TestSemanticNode(
      semanticComponentID: 1,
      semanticDescriptor: descriptor(.button, label: "Pay", enabled: false, clickable: true),
      semanticClickActionTypes: [.tap])
    #expect(button.semanticBehavior?.activatesTap == false)
    #expect(button.resolvedSemanticLabel == "Pay")
  }

  @Test func nodeWithoutSemanticsHasNoElement() {
    let text = TestSemanticNode(semanticComponentID: 1, semanticLocalLabels: ["Title"])
    #expect(text.semanticBehavior == nil)
    #expect(text.resolvedSemanticLabel == nil)
    #expect(text.effectiveSemanticLabels == ["Title"])
  }

  @Test func decodedDocumentResolvesItsButton() throws {
    let data = try NativeTestFixtures.data("TitleCardRemote-640x480.rc")
    let root = try NativeSwiftDocumentSession.open(data: data).snapshot().root
    var behaviors: [NativeAccessibilityBehavior] = []
    func walk(_ node: NativeSwiftNodeSnapshot) {
      if let behavior = node.semanticBehavior { behaviors.append(behavior) }
      node.children.forEach(walk)
    }
    walk(root)
    // The fixture's call to action, which the UIKit evidence also counts as its one button.
    #expect(
      behaviors.contains { $0.state.isClickable || $0.state.elementKind == .button })
  }
}

/// Which child a merging group presses: AndroidX `Component.onClick` at 81a15b38f0c7 asks the
/// children of each parent from the topmost down.
@Suite struct NativeAccessibilityZIndexTests {
  private static let groupID = 1
  private static let firstID = 2
  private static let secondID = 3
  private static let containerID = 4
  private static let siblingID = 5

  /// The zIndex of each of three children, in document order.
  struct ChildZIndexes: CustomTestStringConvertible {
    let inDocumentOrder: [Float]

    /// Every assignment of a negative, the default and a positive zIndex: 27 of them.
    static let all: [ChildZIndexes] = {
      let choices: [Float] = [-1, 0, 2]
      return choices.flatMap { first in
        choices.flatMap { second in
          choices.map { third in ChildZIndexes(inDocumentOrder: [first, second, third]) }
        }
      }
    }()

    /// The highest zIndex, and the last in the document among equal ones.
    var topmostPosition: Int? {
      inDocumentOrder.lastIndex { $0 == inDocumentOrder.max() }
    }

    var testDescription: String { "zIndex \(inDocumentOrder)" }
  }

  private static func button(
    _ componentID: Int, zIndex: Float = 0, mode: NativeAccessibilityMode = .set,
    gestures: [NativeSwiftGestureKind] = [.tap],
    children: [TestSemanticNode] = []
  ) -> TestSemanticNode {
    TestSemanticNode(
      semanticComponentID: componentID,
      semanticDescriptor: descriptor(.button, mode: mode, clickable: true),
      semanticClickActionTypes: gestures, semanticZIndex: zIndex, semanticChildren: children)
  }

  private static func group(_ children: [TestSemanticNode]) -> TestSemanticNode {
    TestSemanticNode(
      semanticComponentID: groupID, semanticDescriptor: descriptor(nil, mode: .merge),
      semanticChildren: children)
  }

  /// A plain container, or a merging group when `isMerging`.
  private static func container(
    zIndex: Float, isMerging: Bool, children: [TestSemanticNode]
  ) -> TestSemanticNode {
    TestSemanticNode(
      semanticComponentID: containerID,
      semanticDescriptor: isMerging ? descriptor(nil, mode: .merge) : nil,
      semanticZIndex: zIndex, semanticChildren: children)
  }

  @Test(arguments: ChildZIndexes.all)
  func aGroupRunsItsTopmostChild(zIndexes: ChildZIndexes) throws {
    let childIDs = [Self.firstID, Self.secondID, Self.siblingID]
    let group = Self.group(
      zip(childIDs, zIndexes.inDocumentOrder).map { Self.button($0, zIndex: $1) })

    let topmost = try #require(zIndexes.topmostPosition)
    #expect(group.semanticBehavior?.componentID == childIDs[topmost])
    #expect(group.semanticBehavior?.activatesTap == true)
    #expect(group.semanticBehavior?.clickActionTypes == [.tap])
  }

  @Test(arguments: [false, true])
  func aRaisedContainerIsAskedFirstAndOrdersItsOwnChildren(isMerging: Bool) {
    let raisedContainer = Self.container(
      zIndex: 1, isMerging: isMerging,
      children: [Self.button(Self.firstID, zIndex: 1), Self.button(Self.secondID)])
    let group = Self.group([raisedContainer, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
  }

  @Test(arguments: [false, true])
  func aNestedZIndexIsNotComparedWithNodesOfAnotherParent(isMerging: Bool) {
    let container = Self.container(
      zIndex: 0, isMerging: isMerging, children: [Self.button(Self.firstID, zIndex: 2)])
    let group = Self.group([Self.button(Self.siblingID, zIndex: 1), container])

    #expect(group.semanticBehavior?.componentID == Self.siblingID)
  }

  @Test func aRaisedClearAndSetChildRunsItsAction() {
    let clearing = Self.button(Self.firstID, zIndex: 1, mode: .clearAndSet)
    let group = Self.group([clearing, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
  }

  /// VoiceOver does not say what is cleared, so the group does not press it.
  @Test func aButtonThatARaisedChildClearsIsNotPressed() {
    let clearing = TestSemanticNode(
      semanticComponentID: Self.containerID,
      semanticDescriptor: descriptor(nil, mode: .clearAndSet, label: "Open"), semanticZIndex: 1,
      semanticChildren: [Self.button(Self.firstID)])
    let group = Self.group([clearing, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.siblingID)
  }

  /// AndroidX `Component.onClick` asks the children of every component, whatever its semantics.
  @Test(arguments: [[], [.longPress], [.doubleTap], [.touchDown]] as [[NativeSwiftGestureKind]])
  func aRaisedLabelledChildWithoutATapPassesOnTheButtonInside(gestures: [NativeSwiftGestureKind]) {
    let labelled = TestSemanticNode(
      semanticComponentID: Self.containerID,
      semanticDescriptor: descriptor(
        nil, mode: .set, label: "Card", clickable: !gestures.isEmpty),
      semanticClickActionTypes: gestures, semanticZIndex: 1,
      semanticChildren: [Self.button(Self.firstID)])
    let group = Self.group([labelled, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
    #expect(group.semanticBehavior?.activatesTap == true)
  }

  /// A card that opens an article must not delete it because a group was put around the card.
  @Test(arguments: [NativeAccessibilityMode.set, .merge, .clearAndSet], [true, false])
  func anElementRunsTheSameTapInsideAGroup(mode: NativeAccessibilityMode, hasOwnTap: Bool) throws {
    let card = TestSemanticNode(
      semanticComponentID: Self.containerID,
      semanticDescriptor: descriptor(nil, mode: mode, label: "Open", clickable: true),
      semanticClickActionTypes: hasOwnTap ? [.tap] : [.longPress],
      semanticChildren: [Self.button(Self.firstID)])
    let group = Self.group([card])

    let byItself = try #require(card.semanticBehavior)
    let inGroup = try #require(group.semanticBehavior)
    #expect(!byItself.activatesTap || inGroup.componentID == byItself.componentID)
    #expect(byItself.activatesTap == (hasOwnTap || mode == .merge))
  }

  @Test func aTopmostInvisibleChildIsPassedOver() {
    var invisible = Self.button(Self.secondID, zIndex: 1)
    invisible.isSemanticallyVisible = false
    let group = Self.group([Self.button(Self.firstID), invisible])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
    #expect(group.semanticBehavior?.activatesTap == true)
  }

  @Test(arguments: [[], [.longPress], [.doubleTap], [.touchDown]] as [[NativeSwiftGestureKind]])
  func aTopmostChildThatTakesNoTapIsPassedOver(gestures: [NativeSwiftGestureKind]) {
    let tapless = Self.button(Self.secondID, zIndex: 1, gestures: gestures)
    let group = Self.group([Self.button(Self.firstID), tapless])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
    #expect(group.semanticBehavior?.activatesTap == true)
  }

  @Test func aRaisedButtonRunsItsOwnTapBeforeAButtonInside() {
    let card = Self.button(Self.containerID, zIndex: 1, children: [Self.button(Self.firstID)])
    let group = Self.group([card, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.containerID)
  }

  /// The gestures of a node that takes a pointer but no tap.
  private static let taplessGestures: [NativeSwiftGestureKind] = [
    .longPress, .doubleTap, .touchDown,
  ]

  @Test(arguments: taplessGestures)
  func aRaisedGroupWithoutATapOfItsOwnGivesItsButtons(gestureOfNested: NativeSwiftGestureKind) {
    var nested = Self.container(
      zIndex: 1, isMerging: true, children: [Self.button(Self.firstID)])
    nested.semanticDescriptor = descriptor(nil, mode: .merge, clickable: true)
    nested.semanticClickActionTypes = [gestureOfNested]
    let group = Self.group([nested, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.firstID)
    #expect(group.semanticBehavior?.activatesTap == true)
  }

  @Test(arguments: taplessGestures)
  func aGroupWithoutATapOfItsOwnRunsItsChilds(gestureOfGroup: NativeSwiftGestureKind) {
    var group = Self.group([Self.button(Self.firstID)])
    group.semanticDescriptor = descriptor(nil, mode: .merge, clickable: true)
    group.semanticClickActionTypes = [gestureOfGroup]

    #expect(group.semanticBehavior?.componentID == Self.firstID)
    #expect(group.semanticBehavior?.activatesTap == true)
    #expect(group.semanticBehavior?.acceptsPointerAction == true)
  }

  /// As a clickable card in Compose, where a button inside is never merged into it
  /// (`SemanticsNode.mergeConfig`). AndroidX's player asks the button first.
  @Test func aGroupWithATapOfItsOwnRunsIt() {
    var group = Self.group([Self.button(Self.firstID, zIndex: 1)])
    group.semanticDescriptor = descriptor(nil, mode: .merge, label: "Open", clickable: true)
    group.semanticClickActionTypes = [.tap]

    #expect(group.semanticBehavior?.componentID == Self.groupID)
    #expect(group.semanticBehavior?.activatesTap == true)
  }

  /// Its children are elements of their own, or are cleared: only merging takes an action over.
  @Test(arguments: [NativeAccessibilityMode.set, .clearAndSet])
  func aNodeThatDoesNotMergeTakesNoTapFromItsChildren(mode: NativeAccessibilityMode) {
    var labelled = Self.group([Self.button(Self.firstID)])
    labelled.semanticDescriptor = descriptor(nil, mode: mode, label: "Group")

    #expect(labelled.semanticBehavior?.componentID == Self.groupID)
    #expect(labelled.semanticBehavior?.activatesTap == false)
  }

  /// A group of a disabled toggle, a tab and a button, each with a label and a state.
  private static func groupOfDifferentChildren(_ zIndexes: ChildZIndexes) -> TestSemanticNode {
    let descriptors = [
      descriptor(.toggle, label: "First", state: "On", enabled: false, clickable: true),
      descriptor(.tab, label: "Second", state: "Off", clickable: true),
      descriptor(.button, label: "Third", state: "Open", clickable: true),
    ]
    let childIDs = [firstID, secondID, siblingID]
    return group(
      zip(childIDs, zip(descriptors, zIndexes.inDocumentOrder)).map { childID, child in
        TestSemanticNode(
          semanticComponentID: childID, semanticDescriptor: child.0,
          semanticClickActionTypes: [.tap], semanticZIndex: child.1)
      })
  }

  @Test(arguments: ChildZIndexes.all)
  func whatAGroupSaysDoesNotDependOnTheZIndex(zIndexes: ChildZIndexes) throws {
    let group = Self.groupOfDifferentChildren(zIndexes)
    let flatGroup = Self.groupOfDifferentChildren(ChildZIndexes(inDocumentOrder: [0, 0, 0]))

    let said = try #require(group.semanticBehavior?.state)
    let saidWithoutZIndex = try #require(flatGroup.semanticBehavior?.state)
    #expect(try #require(group.resolvedSemanticLabel) == flatGroup.resolvedSemanticLabel)
    #expect(said.role == saidWithoutZIndex.role)
    #expect(said.stateDescription == saidWithoutZIndex.stateDescription)
    #expect(said.isEnabled == saidWithoutZIndex.isEnabled)
  }
}

/// What a merging group takes over from the elements inside it. Compose agrees only that a group
/// keeps its own role and state: it takes no role from a child and nothing from a nested group.
@Suite struct NativeAccessibilityNestedMergeTests {
  private static let groupID = 1
  private static let nestedID = 2
  private static let firstChildOfNestedID = 10
  private static let siblingID = 100

  private static func group(
    clickable: Bool = false, _ children: [TestSemanticNode]
  ) -> TestSemanticNode {
    TestSemanticNode(
      semanticComponentID: groupID,
      semanticDescriptor: descriptor(nil, mode: .merge, clickable: clickable),
      semanticClickActionTypes: clickable ? [.tap] : [], semanticChildren: children)
  }

  /// A nested merging element whose descendants are a checkbox "Child state", then a button.
  private static func nested(
    role: NativeAccessibilityRole?, state: String?, clickable: Bool = false
  ) -> TestSemanticNode {
    TestSemanticNode(
      semanticComponentID: nestedID,
      semanticDescriptor: descriptor(role, mode: .merge, state: state, clickable: clickable),
      semanticClickActionTypes: clickable ? [.tap] : [],
      semanticChildren: [
        TestSemanticNode(
          semanticComponentID: firstChildOfNestedID,
          semanticDescriptor: descriptor(.checkbox, state: "Child state")),
        TestSemanticNode(
          semanticComponentID: firstChildOfNestedID + 1,
          semanticDescriptor: descriptor(.button, state: "Later state")),
      ])
  }

  private static let laterSibling = TestSemanticNode(
    semanticComponentID: siblingID,
    semanticDescriptor: descriptor(.dropdownList, state: "Sibling state"))

  @Test(arguments: [nil, .unknown, .tab] as [NativeAccessibilityRole?], [false, true])
  func aGroupTakesTheRoleItsNestedGroupAnnounces(
    roleOfNested: NativeAccessibilityRole?, isNestedClickable: Bool
  ) {
    let nested = Self.nested(role: roleOfNested, state: nil, clickable: isNestedClickable)
    let group = Self.group([nested, Self.laterSibling])

    let expected: NativeAccessibilityElementKind = roleOfNested == .tab ? .tab : .checkbox
    #expect(nested.semanticBehavior?.state.elementKind == expected)
    #expect(group.semanticBehavior?.state.elementKind == expected)
  }

  @Test(arguments: [nil, "Own state"])
  func aGroupTakesTheStateItsNestedGroupAnnounces(stateOfNested: String?) {
    let nested = Self.nested(role: .tab, state: stateOfNested)
    let group = Self.group([nested, Self.laterSibling])

    let expected = stateOfNested ?? "Child state"
    #expect(nested.semanticBehavior?.state.stateDescription == expected)
    #expect(group.semanticBehavior?.state.stateDescription == expected)
  }

  @Test(arguments: [true, false], [true, false])
  func aGroupIsDisabledWhenItsNestedGroupOrAChildOfItIs(
    isNestedEnabled: Bool, isChildOfNestedEnabled: Bool
  ) {
    let nested = TestSemanticNode(
      semanticComponentID: Self.nestedID,
      semanticDescriptor: descriptor(.button, mode: .merge, enabled: isNestedEnabled),
      semanticChildren: [
        TestSemanticNode(
          semanticComponentID: Self.firstChildOfNestedID, semanticDescriptor: descriptor(.button)),
        TestSemanticNode(
          semanticComponentID: Self.firstChildOfNestedID + 1,
          semanticDescriptor: descriptor(.button, enabled: isChildOfNestedEnabled)),
      ])
    let group = Self.group([nested])

    let isEnabled = isNestedEnabled && isChildOfNestedEnabled
    #expect(nested.semanticBehavior?.state.isEnabled == isEnabled)
    #expect(group.semanticBehavior?.state.isEnabled == isEnabled)
  }

  /// As in Compose, which merges nothing from below a node that clears (`SemanticsNode.mergeConfig`).
  @Test func aGroupTakesNothingThatItsChildCleared() {
    let cleared = TestSemanticNode(
      semanticComponentID: Self.firstChildOfNestedID,
      semanticDescriptor: descriptor(.checkbox, state: "Cleared state", enabled: false))
    let clearing = TestSemanticNode(
      semanticComponentID: Self.nestedID,
      semanticDescriptor: descriptor(nil, mode: .clearAndSet, label: "Card"),
      semanticChildren: [cleared])
    let group = Self.group([clearing, Self.laterSibling])

    let announced = group.semanticBehavior?.state
    #expect(announced?.elementKind == .dropdownList)
    #expect(announced?.stateDescription == "Sibling state")
    #expect(announced?.isEnabled == true)
  }

  @Test(arguments: [false, true], [nil, .unknown] as [NativeAccessibilityRole?])
  func aClickableChildWithoutARoleLeavesTheRoleToALaterCheckbox(
    isGroupClickable: Bool, roleOfClickable: NativeAccessibilityRole?
  ) {
    let clickable = TestSemanticNode(
      semanticComponentID: Self.nestedID,
      semanticDescriptor: descriptor(roleOfClickable, clickable: true),
      semanticClickActionTypes: [.tap])
    let checkbox = TestSemanticNode(
      semanticComponentID: Self.siblingID, semanticDescriptor: descriptor(.checkbox))
    let group = Self.group(clickable: isGroupClickable, [clickable, checkbox])

    #expect(group.semanticBehavior?.state.elementKind == .checkbox)
  }

  @Test func aRoleReadStopsAtANestedButtonBeforeItsChildren() {
    let childrenOfNested = Self.countingButtons()
    let group = Self.countingGroup(roleOfNested: .button, childrenOfNested)

    let role = group.semanticAnswer(\.role) { $0.role != nil }

    #expect(role == .button)
    #expect(childrenOfNested.map(\.readCount) == childrenOfNested.map { _ in 0 })
  }

  @Test func aRoleReadStopsAtTheFirstChildThatHasOne() throws {
    let childrenOfNested = Self.countingButtons()
    let group = Self.countingGroup(roleOfNested: nil, childrenOfNested)

    let role = group.semanticAnswer(\.role) { $0.role != nil }

    let first = try #require(childrenOfNested.first)
    let later = childrenOfNested.dropFirst()
    #expect(role == .button)
    #expect(first.readCount > 0)
    #expect(later.map(\.readCount) == later.map { _ in 0 })
  }

  /// Shows that the counters of the two tests above see a read.
  @Test func aReadThatIsNeverAnsweredReadsEveryChild() {
    let childrenOfNested = Self.countingButtons()
    let group = Self.countingGroup(roleOfNested: .button, childrenOfNested)

    _ = group.semanticAnswer(\.role) { _ in false }

    #expect(childrenOfNested.allSatisfy { $0.readCount > 0 })
  }

  private static func countingButtons() -> [ReadCountingNode] {
    let manyChildren = 50
    return (0..<manyChildren).map { offset in
      ReadCountingNode(
        componentID: firstChildOfNestedID + offset, descriptor: descriptor(.button), children: [])
    }
  }

  private static func countingGroup(
    roleOfNested: NativeAccessibilityRole?, _ childrenOfNested: [ReadCountingNode]
  ) -> ReadCountingNode {
    let nested = ReadCountingNode(
      componentID: nestedID, descriptor: descriptor(roleOfNested, mode: .merge),
      children: childrenOfNested)
    return ReadCountingNode(
      componentID: groupID, descriptor: descriptor(nil, mode: .merge), children: [nested])
  }
}

/// Counts how often anything but its id is read.
private final class ReadCountingNode: NativeAccessibilityNode {
  let semanticComponentID: Int
  private let descriptor: NativeAccessibilityDescriptor?
  private let children: [ReadCountingNode]
  private(set) var readCount = 0

  init(componentID: Int, descriptor: NativeAccessibilityDescriptor?, children: [ReadCountingNode]) {
    semanticComponentID = componentID
    self.descriptor = descriptor
    self.children = children
  }

  var semanticDescriptor: NativeAccessibilityDescriptor? { counted(descriptor) }
  var semanticLocalLabels: [String] { counted([]) }
  var semanticClickActionTypes: [NativeSwiftGestureKind] { counted([]) }
  var isSemanticallyVisible: Bool { counted(true) }
  var semanticZIndex: Float { counted(0) }
  var semanticChildren: [ReadCountingNode] { counted(children) }

  private func counted<Value>(_ value: Value) -> Value {
    readCount += 1
    return value
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  @Suite struct NativeAppKitAccessibilityTests {
    @MainActor @Test func rolesFollowTheSharedElementKind() {
      typealias Mapping = NativeAppKitAccessibility
      #expect(Mapping.role(for: descriptor(.button).state) == .button)
      #expect(Mapping.role(for: descriptor(.checkbox).state) == .checkBox)
      #expect(Mapping.role(for: descriptor(.toggle).state) == .checkBox)
      #expect(Mapping.subrole(for: .toggle)?.rawValue == "AXSwitch")
      #expect(Mapping.role(for: descriptor(.tab).state) == .radioButton)
      #expect(Mapping.subrole(for: .tab)?.rawValue == "AXTabButton")
      #expect(Mapping.subrole(for: .button) == nil)
      #expect(Mapping.role(for: descriptor(.dropdownList).state) == .popUpButton)
      #expect(Mapping.role(for: descriptor(.image).state) == .image)
      #expect(Mapping.role(for: descriptor(.image, clickable: true).state) == .button)
      #expect(Mapping.role(for: descriptor(nil).state) == .staticText)
      #expect(Mapping.role(for: descriptor(nil, clickable: true).state) == .button)
    }

    @MainActor @Test func identifiersMatchTheUIKitHost() {
      #expect(
        NativeAppKitAccessibility.identifier(for: descriptor(.button).state, componentID: 12)
          == "rc-native-button-12")
      #expect(
        NativeAppKitAccessibility.identifier(for: descriptor(.radioButton).state, componentID: 3)
          == "rc-native-radioButton-3")
    }

    @MainActor @Test func silentContainersAreNotPublished() {
      typealias Mapping = NativeAppKitAccessibility
      #expect(!Mapping.publishes(descriptor(nil).state))
      #expect(!Mapping.publishes(descriptor(.carousel).state))
      #expect(Mapping.publishes(descriptor(.picker, enabled: false).state))
      #expect(Mapping.publishes(descriptor(.button).state))
    }

    /// The only check that each stop condition waits for all that its answer reads.
    @Test func anEarlyStopAnswersAsTheReadOfEveryChildDoes() {
      let descriptors = everyDescriptor()
      let laterChildren: [NativeAccessibilityDescriptor?] = [
        nil, descriptor(nil, clickable: true), descriptor(nil, enabled: false),
        descriptor(.checkbox, state: "Later"),
      ]

      var differing: Set<MacAnswer> = []
      for own in descriptors {
        for first in descriptors {
          for later in laterChildren {
            let children = [first, later].compactMap { $0 }.map {
              TestSemanticNode(semanticComponentID: 2, semanticDescriptor: $0)
            }
            let group = TestSemanticNode(
              semanticComponentID: 1, semanticDescriptor: own, semanticChildren: children)
            for answer in MacAnswer.allCases where !answer.stopsWithTheFullAnswer(for: group) {
              differing.insert(answer)
            }
          }
        }
      }

      #expect(differing == [])
    }

    /// Every role, mode, enablement and clickability, with and without a state.
    private func everyDescriptor() -> [NativeAccessibilityDescriptor] {
      let roles = [nil] + (0...9).map(NativeAccessibilityRole.init(rawValue:))
      return roles.flatMap { role in
        [NativeAccessibilityMode.set, .clearAndSet, .merge].flatMap { mode in
          [true, false].flatMap { enabled in
            [true, false].flatMap { clickable in
              [nil, "On"].map { state in
                descriptor(role, mode: mode, state: state, enabled: enabled, clickable: clickable)
              }
            }
          }
        }
      }
    }
  }

  /// What a getter of the Mac element reads of a group, with the stop condition it reads it by.
  private enum MacAnswer: CaseIterable {
    case role, subrole, value, enabled, identifier, listed

    func stopsWithTheFullAnswer(for group: TestSemanticNode) -> Bool {
      typealias Mapping = NativeAppKitAccessibility
      switch self {
      case .role:
        return matches(group, until: Mapping.hasSettledRole, Mapping.role(for:))
      case .subrole:
        return matches(
          group, until: { $0.mergeRole != nil }, { Mapping.subrole(for: $0.elementKind) })
      case .value:
        return matches(group, until: { $0.stateDescription != nil }, \.stateDescription)
      case .enabled:
        return matches(group, until: { !$0.isEnabled }, \.isEnabled)
      case .identifier:
        let componentID = group.semanticComponentID
        return matches(
          group, until: { $0.mergeRole != nil },
          { Mapping.identifier(for: $0, componentID: componentID) })
      case .listed:
        return matches(group, until: Mapping.publishes, Mapping.publishes)
      }
    }

    private func matches<Answer: Equatable>(
      _ group: TestSemanticNode,
      until isAnswered: (NativeAccessibilityState) -> Bool,
      _ answer: (NativeAccessibilityState) -> Answer
    ) -> Bool {
      group.semanticAnswer(answer, until: isAnswered)
        == group.semanticAnswer(answer) { _ in false }
    }
  }
#endif
