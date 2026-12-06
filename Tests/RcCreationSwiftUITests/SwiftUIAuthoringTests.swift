import Foundation
import RcCreationSwiftUI
import RcNativePlayerCore
import RcWireOperations
import Testing

@Suite struct SwiftUIAuthoringTests {
  @Test func clientCanComposeAViewBodyAndPassTypedInputs() throws {
    struct StatusCard: RemoteView {
      var body: some RemoteView {
        let enabled = RemoteVariable("enabled", default: true)
        RemoteVStack(alignment: .leading, spacing: 8) {
          RemoteText("Delivery").font(.headline)
          RemoteCircle().fill(.green).frame(width: 8, height: 8)
          RemoteToggle("Enabled", isOn: enabled)
          RemoteButton("Refresh") { RemoteAction.host("refresh") }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white)
      }
    }

    func readBody(_ view: some RemoteView) -> some RemoteView { view.body }
    let document = RemoteDocument(width: 240, height: 150) { readBody(StatusCard()) }
    #expect(try renderedNodes(document).contains { $0.text?.value == "Delivery" })
  }

  @Test func explicitSpacingAndAlignmentReachThePlayer() throws {
    let rowSpacing = CGFloat(3)
    let columnSpacing = CGFloat(7)
    let document = RemoteDocument(width: 120, height: 100) {
      RemoteVStack(alignment: .trailing, spacing: columnSpacing) {
        RemoteText("Title")
        RemoteHStack(alignment: .bottom, spacing: rowSpacing) {
          RemoteText("Left")
          RemoteText("Right")
        }
      }
    }
    let nodes = try renderedNodes(document)
    let column = try #require(nodes.first { $0.componentKind == "ColumnLayout" })
    let row = try #require(nodes.first { $0.componentKind == "RowLayout" })
    #expect(column.spacing == Float(columnSpacing))
    #expect(column.horizontalPositioning == NativeSwiftPositioning.end)
    #expect(row.spacing == Float(rowSpacing))
    #expect(row.verticalPositioning == NativeSwiftPositioning.bottom)
    #expect(nodes.compactMap(\.text?.value) == ["Title", "Left", "Right"])
  }

  @Test func shapesSerializeAsCanvasDrawingCommands() throws {
    let document = RemoteDocument(width: 120, height: 100) {
      RemoteHStack(spacing: 2) {
        RemoteRectangle().fill(.red).frame(width: 20, height: 10)
        RemoteCircle().fill(.red).frame(width: 20, height: 10)
        RemoteEllipse().stroke(.red, lineWidth: 2).frame(width: 20, height: 10)
      }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let drawingKinds = operations.compactMap { operation -> String? in
      switch operation {
      case .drawRect: "rectangle"
      case .drawCircle: "circle"
      case .drawOval: "ellipse"
      default: nil
      }
    }
    #expect(drawingKinds == ["rectangle", "circle", "ellipse"])
  }

  @Test func typedColorsAreAcceptedByModifiersAndCanvasDrawing() throws {
    let accent = RemoteColor.red
    let canvas = RemoteCanvas { context, size in
      context.fill(.rect(size.bounds), with: accent)
    }
    let document = RemoteDocument(width: 50, height: 40) {
      canvas.border(accent).tint(accent)
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    #expect(operations.contains { $0.opCode == .drawRect })
    #expect(operations.contains { $0.opCode == .borderModifierOperation })
  }

  @Test func opacityLayersAndClipAreSerializedIndependently() throws {
    let document = RemoteDocument(width: 80, height: 60) {
      RemoteText("Title").opacity(0.25).opacity(0.75).clipped()
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    #expect(operations.filter { $0.opCode == .graphicsLayerModifierOperation }.count == 2)
    #expect(operations.filter { $0.opCode == .clipRectModifierOperation }.count == 1)
  }

  @Test func buttonBuilderEmitsAHostAction() throws {
    let document = RemoteDocument(width: 120, height: 60) {
      RemoteButton("Go") {
        RemoteAction.host("go")
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    let root = try session.snapshot().root
    let buttons = flatten(root).filter(\.isClickable)
    let button = try #require(buttons.first)
    let events = try #require(try session.click(componentID: button.componentID, timeSeconds: 0))
    #expect(events.contains { if case .namedAction(name: "go", _) = $0 { true } else { false } })
  }

  @Test func tapBuilderEmitsNamedEventsInOrderFromAClippedView() throws {
    let accent = RemoteColor.adaptive(light: .hex(0x004784), dark: .hex(0xA5D2FF))
    let document = RemoteDocument(width: 120, height: 60) {
      RemoteText("Details")
        .foregroundStyle(accent)
        .padding(8)
        .background(.white)
        .clipShape(RemoteRectangle())
        .onTapGesture {
          RemoteAction.host("openDetails")
          RemoteAction.host("trackDetailsTap")
        }
    }
    let bytes = try document.encode()
    let operations = try WireDocument.load(from: bytes).operations
    #expect(operations.filter { $0.opCode == .clipRectModifierOperation }.count == 1)

    let session = try NativeSwiftDocumentSession.open(data: Data(bytes))
    let root = try session.snapshot().root
    let clickable = flatten(root).filter(\.isClickable)
    let target = try #require(clickable.first)
    let events = try #require(try session.click(componentID: target.componentID, timeSeconds: 0))
    let names = events.compactMap { event -> String? in
      if case .namedAction(let name, _) = event { name } else { nil }
    }
    #expect(names == ["openDetails", "trackDetailsTap"])
  }

  @Test func aToggleAndAnotherViewShareTheSameDocumentVariable() throws {
    let wifi = RemoteVariable("wifi", default: false)
    let document = RemoteDocument(width: 240, height: 100) {
      RemoteVStack(alignment: .leading, spacing: 8) {
        RemoteToggle("Wi-Fi", isOn: wifi)
        RemoteText("Connected").visible(if: RemoteBool(wifi))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    func visibleNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      guard node.visibility == NativeSwiftVisibility.visible else { return [] }
      return [node] + node.children.flatMap(visibleNodes)
    }

    let before = visibleNodes(try session.snapshot().root)
    #expect(!before.contains { $0.text?.value == "Connected" })
    let toggle = try #require(before.first { $0.isClickable })
    _ = try session.click(componentID: toggle.componentID, timeSeconds: 0)
    let after = visibleNodes(try session.snapshot().root)
    #expect(after.contains { $0.text?.value == "Connected" })
  }

  @Test func aSwitchSelectsAnAuthoredBranchAfterAPlayerAction() throws {
    enum Page: RemoteStateValue { case summary, details }
    let page = RemoteVariable("page", default: Page.summary)
    let document = RemoteDocument(width: 160, height: 100) {
      RemoteVStack(spacing: 8) {
        RemoteSwitch(page) { selected in
          switch selected {
          case .summary: RemoteText("Summary")
          case .details: RemoteText("Details")
          }
        }
        RemoteButton("Show details") { RemoteAction.set(page, to: .details) }
      }
    }
    let bytes = try document.encode()
    let operations = try WireDocument.load(from: bytes).operations
    #expect(operations.filter { $0.opCode == .stateLayout }.count == 1)

    let session = try NativeSwiftDocumentSession.open(data: Data(bytes))
    let initial = try visibleNodes(session.snapshot().root)
    #expect(initial.compactMap(\.text?.value) == ["Summary", "Show details"])
    let button = try #require(initial.first { $0.isClickable })
    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
    #expect(
      try visibleNodes(session.snapshot().root).compactMap(\.text?.value) == [
        "Details", "Show details",
      ])
  }

  @Test func conditionalBranchesRespondToAHostWrite() throws {
    let expanded = RemoteVariable("expanded", default: false)
    let document = RemoteDocument(width: 160, height: 100) {
      RemoteVStack(spacing: 8) {
        RemoteIf(RemoteBool(expanded)) {
          RemoteText("Details")
        } else: {
          RemoteText("Summary")
        }
        RemoteIf(RemoteBool(expanded)) {
          RemoteText("More")
        }
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    #expect(try visibleNodes(session.snapshot().root).compactMap(\.text?.value) == ["Summary"])
    #expect(session.setInteger(1, for: expanded.name))
    #expect(
      try visibleNodes(session.snapshot().root).compactMap(\.text?.value) == ["Details", "More"])
  }

  @Test(arguments: [10, -10])
  func integerSwitchClampsBothEndsOfAnOffsetRange(start: Int) throws {
    let selection = RemoteVariable("selection", default: start)
    let document = RemoteDocument(width: 100, height: 40) {
      RemoteSwitch(RemoteInt(selection), in: start..<(start + 2)) { index in
        RemoteText(index == start ? "First" : "Last")
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    #expect(session.setInteger(Int(Int32.min), for: selection.name))
    #expect(try visibleNodes(session.snapshot().root).compactMap(\.text?.value) == ["First"])
    #expect(session.setInteger(Int(Int32.max), for: selection.name))
    #expect(try visibleNodes(session.snapshot().root).compactMap(\.text?.value) == ["Last"])
  }

  private func visibleNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    guard node.visibility == NativeSwiftVisibility.visible else { return [] }
    return [node] + node.children.flatMap(visibleNodes)
  }

  private func renderedNodes(_ document: RemoteDocument) throws -> [NativeSwiftNodeSnapshot] {
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))
    return flatten(try session.snapshot().root)
  }

  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }
}
