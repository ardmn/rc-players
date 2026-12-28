import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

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
