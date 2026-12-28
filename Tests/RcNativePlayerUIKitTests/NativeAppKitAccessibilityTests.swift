#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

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
        descriptor(.toggle, state: "Later"),
      ]

      for own in descriptors {
        for first in descriptors {
          for later in laterChildren {
            let childDescriptors = [first, later].compactMap { $0 }
            let children = childDescriptors.map {
              TestSemanticNode(semanticComponentID: 2, semanticDescriptor: $0)
            }
            let group = TestSemanticNode(
              semanticComponentID: 1, semanticDescriptor: own, semanticChildren: children)
            if let getter = getterThatDiffersFromTheFullRead(of: group) {
              Issue.record("\(getter) differs for \(own) with \(childDescriptors)")
              return
            }
          }
        }
      }
    }

    private func getterThatDiffersFromTheFullRead(of group: TestSemanticNode) -> String? {
      typealias Mapping = NativeAppKitAccessibility
      let full = group.semanticAnswer({ $0 }, until: { _ in false })
      let identifier = full.map {
        Mapping.identifier(for: $0, componentID: group.semanticComponentID)
      }
      let agreements: [(getter: String, isSame: Bool)] = [
        ("role", Mapping.role(of: group) == full.map(Mapping.role(for:))),
        (
          "subrole",
          Mapping.subrole(of: group) == full.flatMap { Mapping.subrole(for: $0.elementKind) }
        ),
        ("value", Mapping.value(of: group) == full?.stateDescription),
        ("enabled", Mapping.isEnabled(group) == full?.isEnabled),
        ("identifier", Mapping.identifier(of: group) == identifier),
        ("listed", Mapping.publishes(of: group) == full.map(Mapping.publishes(_:))),
      ]
      return agreements.first { !$0.isSame }?.getter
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
#endif
