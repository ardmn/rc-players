import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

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

  /// An element in a row says its name and its text, and the text again as it draws it.
  @Test(arguments: [NativeAccessibilityMode.set, .merge])
  func aMergingNodeReadsTheWordsOfAnElementInItOnce(mode: NativeAccessibilityMode) {
    let label = TestSemanticNode(
      semanticComponentID: 2,
      semanticDescriptor: descriptor(nil, mode: mode, label: "Mail", text: "Inbox"),
      semanticLocalLabels: ["Inbox"])
    let row = TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: descriptor(.button, mode: .merge),
      semanticChildren: [label])

    #expect(row.resolvedSemanticLabel == "Mail, Inbox")
  }

  /// Only a node that merges speaks for the elements in it.
  @Test func aMergingNodeReadsTheElementsInANamedOne() {
    let detail = TestSemanticNode(
      semanticComponentID: 3, semanticDescriptor: descriptor(nil, label: "3 unread"))
    let mail = TestSemanticNode(
      semanticComponentID: 2, semanticDescriptor: descriptor(nil, label: "Mail"),
      semanticChildren: [detail])
    let row = TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: descriptor(.button, mode: .merge),
      semanticChildren: [mail])

    #expect(row.resolvedSemanticLabel == "Mail, 3 unread")
  }

  /// "Adults, 2, Children" would leave the second number out.
  @Test(arguments: [NativeAccessibilityMode.set, .merge, .clearAndSet])
  func aMergingNodeReadsTheSameNumberOfEachGroupInIt(mode: NativeAccessibilityMode) {
    let groups = ["Adults", "Children"].enumerated().map { index, name in
      TestSemanticNode(
        semanticComponentID: index + 2,
        semanticDescriptor: descriptor(nil, mode: mode, label: name, text: "2"),
        semanticLocalLabels: ["2"])
    }
    let row = TestSemanticNode(
      semanticComponentID: 1, semanticDescriptor: descriptor(.button, mode: .merge),
      semanticChildren: groups)

    #expect(row.resolvedSemanticLabel == "Adults, 2, Children, 2")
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
