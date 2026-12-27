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
      NativeAccessibilityDescriptor(
        role: NativeAccessibilityRole(rawValue: role), mode: .set,
        contentDescription: nil, text: nil, stateDescription: nil,
        isEnabled: true, isClickable: false
      ).elementKind
    }
    #expect(resolvedKinds == roleKinds)

    let merged = NativeAccessibilityDescriptor(
      role: .toggle,
      mode: .merge,
      contentDescription: "Wi-Fi",
      text: "Wi-Fi",
      stateDescription: "Connected",
      isEnabled: true,
      isClickable: true)
    #expect(merged.elementKind == .toggle)
    #expect(merged.hidesDescendants)
    #expect(merged.resolvedLabel(descendantLabels: ["Network", "Network"]) == "Wi-Fi, Network")
    var mergedChild = merged
    mergedChild.mergeBehavior(
      of: NativeAccessibilityDescriptor(
        role: .button, mode: .set, contentDescription: "Open", text: nil,
        stateDescription: "Expanded", isEnabled: true, isClickable: true))
    #expect(mergedChild.role == .toggle)
    #expect(mergedChild.isClickable)
    #expect(mergedChild.stateDescription == "Connected")

    var rolelessMerge = NativeAccessibilityDescriptor(
      role: nil, mode: .merge, contentDescription: nil, text: nil, stateDescription: nil,
      isEnabled: true, isClickable: false
    )
    rolelessMerge.mergeBehavior(
      of: NativeAccessibilityDescriptor(
        role: .button, mode: .set, contentDescription: "Open", text: nil,
        stateDescription: "Expanded", isEnabled: true, isClickable: true))
    #expect(rolelessMerge.elementKind == .button)
    #expect(rolelessMerge.stateDescription == "Expanded")

    var unknownRoleMerge = NativeAccessibilityDescriptor(
      role: .unknown, mode: .merge, contentDescription: nil, text: nil, stateDescription: nil,
      isEnabled: true, isClickable: false
    )
    unknownRoleMerge.mergeBehavior(
      of: NativeAccessibilityDescriptor(
        role: .button, mode: .set, contentDescription: "Open", text: nil,
        stateDescription: nil, isEnabled: true, isClickable: true))
    #expect(unknownRoleMerge.role == .button)
    #expect(unknownRoleMerge.elementKind == .button)

    let cleared = NativeAccessibilityDescriptor(
      role: .image,
      mode: .clearAndSet,
      contentDescription: "Runner",
      text: nil,
      stateDescription: nil,
      isEnabled: false,
      isClickable: false)
    #expect(cleared.elementKind == .image)
    #expect(cleared.resolvedLabel(descendantLabels: ["hidden"]) == "Runner")

    let inferredButton = NativeAccessibilityDescriptor(
      role: nil,
      mode: .set,
      contentDescription: nil,
      text: nil,
      stateDescription: nil,
      isEnabled: true,
      isClickable: true)
    #expect(inferredButton.elementKind == .button)
    #expect(inferredButton.hidesDescendants)
    #expect(
      inferredButton.resolvedLabel(descendantLabels: ["Morning run", "5.2 km · 28 min"])
        == "Morning run, 5.2 km · 28 min")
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
    role: role, mode: mode, contentDescription: label, text: nil, stateDescription: state,
    isEnabled: enabled, isClickable: clickable)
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
    #expect(behavior?.descriptor.elementKind == .button)
    #expect(behavior?.descriptor.hidesDescendants == true)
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
      behaviors.contains { $0.descriptor.isClickable || $0.descriptor.elementKind == .button })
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

  @Test func aRaisedClickWithoutSemanticsIsNotPressed() {
    let silent = TestSemanticNode(
      semanticComponentID: Self.firstID, semanticClickActionTypes: [.tap], semanticZIndex: 1)
    let group = Self.group([silent, Self.button(Self.siblingID)])

    #expect(group.semanticBehavior?.componentID == Self.siblingID)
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

    let said = try #require(group.semanticBehavior?.descriptor)
    let saidWithoutZIndex = try #require(flatGroup.semanticBehavior?.descriptor)
    #expect(try #require(group.resolvedSemanticLabel) == flatGroup.resolvedSemanticLabel)
    #expect(said.role == saidWithoutZIndex.role)
    #expect(said.stateDescription == saidWithoutZIndex.stateDescription)
    #expect(said.isEnabled == saidWithoutZIndex.isEnabled)
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  @Suite struct NativeAppKitAccessibilityTests {
    @MainActor @Test func rolesFollowTheSharedElementKind() {
      typealias Mapping = NativeAppKitAccessibility
      #expect(Mapping.role(for: descriptor(.button)) == .button)
      #expect(Mapping.role(for: descriptor(.checkbox)) == .checkBox)
      #expect(Mapping.role(for: descriptor(.toggle)) == .checkBox)
      #expect(Mapping.subrole(for: .toggle)?.rawValue == "AXSwitch")
      #expect(Mapping.role(for: descriptor(.tab)) == .radioButton)
      #expect(Mapping.subrole(for: .tab)?.rawValue == "AXTabButton")
      #expect(Mapping.subrole(for: .button) == nil)
      #expect(Mapping.role(for: descriptor(.dropdownList)) == .popUpButton)
      #expect(Mapping.role(for: descriptor(.image)) == .image)
      #expect(Mapping.role(for: descriptor(.image, clickable: true)) == .button)
      #expect(Mapping.role(for: descriptor(nil)) == .staticText)
      #expect(Mapping.role(for: descriptor(nil, clickable: true)) == .button)
    }

    @MainActor @Test func identifiersMatchTheUIKitHost() {
      #expect(
        NativeAppKitAccessibility.identifier(for: descriptor(.button), componentID: 12)
          == "rc-native-button-12")
      #expect(
        NativeAppKitAccessibility.identifier(for: descriptor(.radioButton), componentID: 3)
          == "rc-native-radioButton-3")
    }

    @MainActor @Test func silentContainersAreNotPublished() {
      typealias Mapping = NativeAppKitAccessibility
      #expect(!Mapping.publishes(descriptor(nil), activates: false))
      #expect(!Mapping.publishes(descriptor(.carousel), activates: false))
      #expect(Mapping.publishes(descriptor(.picker, enabled: false), activates: false))
      #expect(Mapping.publishes(descriptor(.button), activates: false))
    }
  }
#endif
