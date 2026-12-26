#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Every accessibility press runs the button's action, as every `accessibilityPerformPress()` of
  /// an `NSButton` does.
  @MainActor @Suite struct NativeAppKitRepeatedPressTests {
    private static let side = 100
    private static let buttonID = 10
    private static let label = "Add"

    private static func document() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let labelTextID = 42
      let wire = NativeTestWire()
      wire.header(width: side, height: side)
      wire.u8(Op.dataText).int(labelTextID).utf8(label)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(buttonID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(side))
      }
      // The content description; no text or state description; then the mode, enabled and clickable.
      wire.u8(Op.accessibilitySemantics).int(labelTextID).u8(NativeSwiftAccessibilityRole.button)
        .int(0).int(0).u8(NativeSwiftAccessibilityMode.set).u8(1).u8(1)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(buttonID)
      wire.end()
      wire.u8(Op.layoutContent).int(buttonID + NativeTestWire.contentIDOffset)
      wire.end(3)
      return wire.data
    }

    @Test func everyPressRunsTheActionWhileTheAppHasNoNewEvent() throws {
      var actions: [RemoteComposeNativePlayerEvent] = []
      let player = try NativeAppKitWindowController.makeView(
        data: Self.document(), onEvent: { actions.append($0) })
      player.frame = NSRect(x: 0, y: 0, width: Self.side, height: Self.side)
      player.layoutSubtreeIfNeeded()
      let button = try #require(
        (player.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == Self.label })
      let lastEvent = try takeAnEvent()

      for press in 1...2 {
        #expect(button.accessibilityPerformPress())
        #expect(actions == Array(repeating: .action(id: Self.buttonID), count: press))
      }

      #expect(NSApplication.shared.currentEvent === lastEvent)
    }

    /// Makes an event the application's current one, as one that came before the presses is.
    ///
    /// Posting an event stops the running loop, and the test process ends with the main one: the
    /// event is taken in a loop of its own.
    private func takeAnEvent() throws -> NSEvent {
      let event = try #require(
        NSEvent.otherEvent(
          with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 1,
          windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0))
      var taken: NSEvent?
      let mode = "RepeatedPressTests" as CFString
      CFRunLoopPerformBlock(CFRunLoopGetMain(), mode) {
        MainActor.assumeIsolated {
          NSApplication.shared.postEvent(event, atStart: true)
          taken = NSApplication.shared.nextEvent(
            matching: .applicationDefined, until: .distantPast, inMode: .eventTracking,
            dequeue: true)
        }
      }
      CFRunLoopRunInMode(CFRunLoopMode(mode), 1, true)
      return try #require(taken)
    }
  }
#endif
