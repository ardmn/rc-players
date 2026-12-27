#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Which components VoiceOver on the iPhone is given, and in which order: the merged tree of
  /// AndroidX `CoreDocumentAccessibility.semanticallyRelevantChildComponents`.
  @MainActor @Suite struct NativeUIKitAccessibilityElementsTests {
    enum Outer: CaseIterable {
      case withoutSemantics, labelledImage, unlabelledButton, merging, clearing
    }

    enum Content: CaseIterable {
      case button, mergingGroupOfButton, nothing
    }

    /// A merged label is the component's own, then those inside it.
    nonisolated static let labelsWhenVisible: [(Outer, Content, [String])] = [
      (.withoutSemantics, .button, ["First", "Go", "Last"]),
      (.withoutSemantics, .mergingGroupOfButton, ["First", "Group, Go", "Last"]),
      (.withoutSemantics, .nothing, ["First", "Last"]),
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

    /// The labels of the document view's elements, "" for an element without one.
    private func listedLabels(of document: ElementsDocument) async throws -> [String] {
      let player = RemoteComposeNativePlayerView(data: document.wire.data, resourceResolver: nil)
      try await waitUntil("the document opens") { !player.isOpeningDocument }
      let side = CGFloat(ElementsDocument.side)
      player.frame = CGRect(x: 0, y: 0, width: side, height: side)
      player.layoutIfNeeded()
      let elements = try #require(player.subviews.compactMap(\.accessibilityElements).first)
      return try elements.map { try #require($0 as? NSObject).accessibilityLabel ?? "" }
    }
  }

  /// The button First, the outer component around its content, and the button Last.
  private struct ElementsDocument {
    private typealias Op = NativeSwiftWireOpcode
    private typealias Mode = NativeSwiftAccessibilityMode
    private typealias Role = NativeSwiftAccessibilityRole

    private enum ComponentID: Int {
      case first = 10
      case outer, group, go, last
    }

    static let side = 200
    private static let boxSide: Float = 40
    private static let visibilityID = 500
    private static let texts = ["First", "Outer", "Group", "Go", "Last"]
    /// The data id of the first of `texts`; the others follow it.
    private static let firstTextID = 42
    let wire = NativeTestWire()

    init(
      outer: NativeUIKitAccessibilityElementsTests.Outer,
      content: NativeUIKitAccessibilityElementsTests.Content,
      visibility: Int = NativeSwiftVisibility.visible
    ) {
      wire.header(width: Self.side, height: Self.side)
      for (index, text) in Self.texts.enumerated() {
        wire.u8(Op.dataText).int(Self.firstTextID + index).utf8(text)
      }
      wire.u8(Op.dataInt).int(Self.visibilityID).int(visibility)
      wire.beginRoot()
      button(.first, "First")
      beginBox(.outer)
      wire.u8(Op.modifierVisibility).int(Self.visibilityID)
      switch outer {
      case .withoutSemantics: break
      case .labelledImage: semantics("Outer", Role.image, Mode.set)
      case .unlabelledButton: click(.outer, label: nil)
      case .merging: semantics("Outer", Role.unknown, Mode.merge)
      case .clearing: semantics("Outer", Role.unknown, Mode.clearAndSet)
      }
      beginContent(.outer)
      switch content {
      case .button: button(.go, "Go")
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

    private func button(_ id: ComponentID, _ label: String) {
      beginBox(id)
      click(id, label: label)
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

    /// A button's semantics, and a click that runs the host action `id`.
    private func click(_ id: ComponentID, label: String?) {
      semantics(label, Role.button, Mode.set, clickable: true)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(id.rawValue)
      wire.end()
    }

    private func semantics(_ label: String?, _ role: Int, _ mode: Int, clickable: Bool = false) {
      let none = 0
      let textIndex = label.flatMap { Self.texts.firstIndex(of: $0) }
      let labelID = textIndex.map { Self.firstTextID + $0 } ?? none
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(labelID).u8(role).int(none)
        .int(none).u8(mode).u8(1).u8(clickable ? 1 : 0)
    }
  }
#endif
