import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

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
