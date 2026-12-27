#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Which components VoiceOver on the iPhone is given, and in which order. As in AndroidX
  /// `CoreDocumentAccessibility.semanticallyRelevantChildComponents`, except that a button without
  /// a label stands for what it holds.
  @MainActor @Suite struct NativeUIKitAccessibilityElementsTests {
    enum Outer: CaseIterable {
      case withoutSemantics, nothingToSay, labelledImage, unlabelledButton, merging, clearing
    }

    enum Content: CaseIterable {
      case button, mergingGroupOfButton, nothing
    }

    /// A merged label is the component's own, then those inside it.
    nonisolated static let labelsWhenVisible: [(Outer, Content, [String])] = [
      (.withoutSemantics, .button, ["First", "Go", "Last"]),
      (.withoutSemantics, .mergingGroupOfButton, ["First", "Group, Go", "Last"]),
      (.withoutSemantics, .nothing, ["First", "Last"]),
      (.nothingToSay, .button, ["First", "Go", "Last"]),
      (.nothingToSay, .mergingGroupOfButton, ["First", "Group, Go", "Last"]),
      (.nothingToSay, .nothing, ["First", "Last"]),
      (.labelledImage, .button, ["First", "Outer", "Go", "Last"]),
      (.labelledImage, .mergingGroupOfButton, ["First", "Outer", "Group, Go", "Last"]),
      (.labelledImage, .nothing, ["First", "Outer", "Last"]),
      (.unlabelledButton, .button, ["First", "Go", "Last"]),
      (.unlabelledButton, .mergingGroupOfButton, ["First", "Group, Go", "Last"]),
      (.unlabelledButton, .nothing, ["First", "", "Last"]),
      (.merging, .button, ["First", "Outer, Go", "Last"]),
      (.merging, .mergingGroupOfButton, ["First", "Outer, Group, Go", "Last"]),
      (.merging, .nothing, ["First", "Outer", "Last"]),
      (.clearing, .button, ["First", "Outer", "Last"]),
      (.clearing, .mergingGroupOfButton, ["First", "Outer", "Last"]),
      (.clearing, .nothing, ["First", "Outer", "Last"]),
    ]

    @Test(arguments: labelsWhenVisible)
    func aVisibleComponentIsListedByItsMode(
      outer: Outer, content: Content, expectedLabels: [String]
    ) async throws {
      let document = ElementsDocument(outer: outer, content: content)

      let labels = try await listedLabels(of: document)

      #expect(labels == expectedLabels)
    }

    @Test(arguments: Outer.allCases, Content.allCases)
    func aHiddenComponentListsNothing(outer: Outer, content: Content) async throws {
      for hidden in [NativeSwiftVisibility.invisible, NativeSwiftVisibility.gone] {
        let document = ElementsDocument(outer: outer, content: content, visibility: hidden)

        let labels = try await listedLabels(of: document)

        #expect(labels == ["First", "Last"], "visibility \(hidden)")
      }
    }

    @Test func aButtonWithoutALabelIsListedInsteadOfTheButtonInside() async throws {
      let document = ElementsDocument(outer: .unlabelledButton, content: .button)

      let identifiers = try await listedElements(of: document).map(\.accessibilityIdentifier)

      #expect(
        identifiers == [
          "rc-native-button-\(ElementsDocument.ComponentID.first.rawValue)",
          "rc-native-button-\(ElementsDocument.ComponentID.outer.rawValue)",
          "rc-native-button-\(ElementsDocument.ComponentID.last.rawValue)",
        ])
    }

    @Test(
      arguments: [
        (NativeSwiftAccessibilityRole.checkbox, "checkbox"),
        (NativeSwiftAccessibilityRole.radioButton, "radioButton"),
      ])
    func theIdentifierNamesTheRoleAGroupTakesFromItsChild(
      roleOfChild: Int, kind: String
    ) async throws {
      let document = ElementsDocument(
        outer: .merging, content: .button, roleOfGo: roleOfChild)

      let identifiers = try await listedElements(of: document).map(\.accessibilityIdentifier)

      #expect(
        identifiers == [
          "rc-native-button-\(ElementsDocument.ComponentID.first.rawValue)",
          "rc-native-\(kind)-\(ElementsDocument.ComponentID.outer.rawValue)",
          "rc-native-button-\(ElementsDocument.ComponentID.last.rawValue)",
        ])
    }

    /// AndroidX asks the children of a component by `zIndex` only from the compositional version on,
    /// before it from the last declared (`Component.onClick` at 81a15b38f0c7).
    @Test(
      arguments: [
        (NativeSwiftMeasureVersion.enforceConstraints, ElementsDocument.HostAction.shared),
        (NativeSwiftMeasureVersion.compositional, .other),
      ])
    func aGroupRunsTheActionOfTheButtonThatItsVersionPutsOnTop(
      measureVersion: Int, expected: ElementsDocument.HostAction
    ) async throws {
      let document = ElementsDocument(groupOfOverlappingButtonsIn: measureVersion)
      var events: [RemoteComposeNativePlayerEvent] = []
      let player = try await openPlayer(document) { events.append($0) }
      let listed = try elements(of: player)
      try #require(listed.count == 1)

      let isActivated = listed[0].accessibilityActivate()
      try await waitUntil("the host gets an action") { !events.isEmpty }

      #expect(isActivated)
      #expect(events == [.action(id: expected.rawValue)])
    }

    struct GroupAroundButton: Sendable {
      var roleOfButton = NativeSwiftAccessibilityRole.button
      var stateOfButton: String?
      var isButtonEnabled = true
      let traits: UIAccessibilityTraits
    }

    /// The group takes its button's role and state, is disabled when the button is, and is
    /// clickable when the button is (AndroidX `BaseSemanticNodeApplier` says the same of one node).
    @Test(
      arguments: [
        GroupAroundButton(traits: .button),
        GroupAroundButton(
          roleOfButton: NativeSwiftAccessibilityRole.checkbox,
          stateOfButton: ElementsDocument.state, traits: .button),
        GroupAroundButton(
          roleOfButton: NativeSwiftAccessibilityRole.image, traits: [.image, .button]),
        GroupAroundButton(isButtonEnabled: false, traits: [.button, .notEnabled]),
        GroupAroundButton(
          roleOfButton: NativeSwiftAccessibilityRole.image, isButtonEnabled: false,
          traits: [.image, .button, .notEnabled]),
      ])
    func aGroupAnnouncesWhatItTakesFromItsButton(group: GroupAroundButton) async throws {
      let document = ElementsDocument(
        outer: .merging, content: .button, roleOfGo: group.roleOfButton,
        stateOfGo: group.stateOfButton, isGoEnabled: group.isButtonEnabled)

      let listed = try await listedElements(of: document)
      try #require(listed.count == 3)
      let element = listed[1]
      let isActivated = element.accessibilityActivate()

      #expect(element.accessibilityTraits == group.traits)
      #expect(element.accessibilityValue == group.stateOfButton)
      #expect(isActivated == group.isButtonEnabled)
    }

    /// The labels of the listed elements, "" for an element without one.
    private func listedLabels(of document: ElementsDocument) async throws -> [String] {
      try await listedElements(of: document).map { $0.accessibilityLabel ?? "" }
    }

    private func listedElements(of document: ElementsDocument) async throws
      -> [UIAccessibilityElement]
    {
      try elements(of: try await openPlayer(document))
    }

    /// A player that has opened and laid out the document.
    private func openPlayer(
      _ document: ElementsDocument,
      onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in }
    ) async throws -> RemoteComposeNativePlayerView {
      let player = RemoteComposeNativePlayerView(
        data: document.wire.data, resourceResolver: nil, onEvent: onEvent)
      try await waitUntil("the document opens") { !player.isOpeningDocument }
      let side = CGFloat(ElementsDocument.side)
      player.frame = CGRect(x: 0, y: 0, width: side, height: side)
      player.layoutIfNeeded()
      return player
    }

    /// The elements the document view gives VoiceOver.
    private func elements(
      of player: RemoteComposeNativePlayerView
    ) throws -> [UIAccessibilityElement] {
      let elements = try #require(player.subviews.compactMap(\.accessibilityElements).first)
      return try elements.map { try #require($0 as? UIAccessibilityElement) }
    }
  }

  /// The button First, the outer component around its content, and the button Last.
  struct ElementsDocument {
    private typealias Op = NativeSwiftWireOpcode
    private typealias Mode = NativeSwiftAccessibilityMode
    private typealias Role = NativeSwiftAccessibilityRole

    enum ComponentID: Int {
      case first = 10
      case outer, group, go, last
      case firstOverlapping, secondOverlapping, thirdOverlapping
    }

    /// What the overlapping buttons run: the first and the third the shared one.
    enum HostAction: Int {
      case shared = 50
      case other
    }

    static let side = 200
    private static let boxSide: Float = 40
    private static let visibilityID = 500
    static let state = "Done"
    private static let texts = ["First", "Outer", "Group", "Go", "Last", state]
    /// The data id of the first of `texts`; the others follow it.
    private static let firstTextID = 42
    let wire = NativeTestWire()

    init(
      outer: NativeUIKitAccessibilityElementsTests.Outer,
      content: NativeUIKitAccessibilityElementsTests.Content,
      visibility: Int = NativeSwiftVisibility.visible,
      roleOfGo: Int = NativeSwiftAccessibilityRole.button,
      stateOfGo: String? = nil,
      isGoEnabled: Bool = true
    ) {
      wire.header(width: Self.side, height: Self.side)
      writeTexts()
      wire.u8(Op.dataInt).int(Self.visibilityID).int(visibility)
      wire.beginRoot()
      button(.first, "First")
      beginBox(.outer)
      wire.u8(Op.modifierVisibility).int(Self.visibilityID)
      switch outer {
      case .withoutSemantics: break
      case .nothingToSay: semantics(nil, Role.unknown, Mode.set)
      case .labelledImage: semantics("Outer", Role.image, Mode.set)
      case .unlabelledButton: click(.outer, label: nil)
      case .merging: semantics("Outer", Role.unknown, Mode.merge)
      case .clearing: semantics("Outer", Role.unknown, Mode.clearAndSet)
      }
      beginContent(.outer)
      switch content {
      case .button:
        button(.go, "Go", role: roleOfGo, state: stateOfGo, isEnabled: isGoEnabled)
      case .mergingGroupOfButton:
        beginBox(.group)
        semantics("Group", Role.unknown, Mode.merge)
        beginContent(.group)
        button(.go, "Go")
        wire.end(2)
      case .nothing: break
      }
      wire.end(2)
      button(.last, "Last")
      wire.end()
    }

    /// Only a merging group, without a tap of its own, around three buttons on top of each other.
    init(groupOfOverlappingButtonsIn measureVersion: Int) {
      let headerEntries = [
        (NativeSwiftHeaderKey.documentWidth, Self.side),
        (NativeSwiftHeaderKey.documentHeight, Self.side),
        (NativeSwiftHeaderKey.featureMeasureVersion, measureVersion),
      ]
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(headerEntries.count)
      for (key, value) in headerEntries {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      writeTexts()
      wire.beginRoot()
      beginBox(.group)
      semantics("Group", Role.unknown, Mode.merge)
      beginContent(.group)
      overlappingButton(.firstOverlapping, zIndex: 0, action: .shared)
      overlappingButton(.secondOverlapping, zIndex: 0.5, action: .other)
      overlappingButton(.thirdOverlapping, zIndex: 0, action: .shared)
      wire.end(2)
      wire.end()
    }

    private func overlappingButton(_ id: ComponentID, zIndex: Float, action: HostAction) {
      beginBox(id)
      wire.u8(Op.modifierZindex).float(zIndex)
      semantics(nil, Role.button, Mode.set, clickable: true)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(action.rawValue)
      wire.end()
      beginContent(id)
      wire.end(2)
    }

    private func writeTexts() {
      for (index, text) in Self.texts.enumerated() {
        wire.u8(Op.dataText).int(Self.firstTextID + index).utf8(text)
      }
    }

    private func button(
      _ id: ComponentID, _ label: String, role: Int = Role.button, state: String? = nil,
      isEnabled: Bool = true
    ) {
      beginBox(id)
      click(id, label: label, role: role, state: state, isEnabled: isEnabled)
      beginContent(id)
      wire.end(2)
    }

    private func beginBox(_ id: ComponentID) {
      wire.u8(Op.layoutBox).int(id.rawValue).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Self.boxSide)
      }
    }

    private func beginContent(_ id: ComponentID) {
      wire.u8(Op.layoutContent).int(id.rawValue + NativeTestWire.contentIDOffset)
    }

    /// The semantics of a button, or of another `role`, and a click that runs the host action `id`.
    private func click(
      _ id: ComponentID, label: String?, role: Int = Role.button, state: String? = nil,
      isEnabled: Bool = true
    ) {
      semantics(label, role, Mode.set, clickable: true, state: state, isEnabled: isEnabled)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(id.rawValue)
      wire.end()
    }

    private func semantics(
      _ label: String?, _ role: Int, _ mode: Int, clickable: Bool = false, state: String? = nil,
      isEnabled: Bool = true
    ) {
      let none = 0
      func dataID(of text: String?) -> Int {
        text.flatMap { Self.texts.firstIndex(of: $0) }.map { Self.firstTextID + $0 } ?? none
      }
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(dataID(of: label)).u8(role).int(none)
        .int(dataID(of: state)).u8(mode).u8(isEnabled ? 1 : 0).u8(clickable ? 1 : 0)
    }
  }
#endif
