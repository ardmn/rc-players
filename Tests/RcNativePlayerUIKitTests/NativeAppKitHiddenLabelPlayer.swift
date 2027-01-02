#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Keeps the player at its top left corner while it is resized.
  private final class TopLeftContainer: NSView {
    override var isFlipped: Bool { true }
  }

  /// One window for every case, as hundreds of them took the Mac's login session down.
  @MainActor enum SharedTestWindow {
    /// Gives the elements screen coordinates. Deferred and never shown, so WindowServer holds none.
    static let window: NSWindow = {
      let window = NSWindow(
        contentRect: NSRect(
          x: 0, y: 0, width: HiddenLabelSides.large, height: HiddenLabelSides.large),
        styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      return window
    }()

    static func clear() {
      window.contentView = nil
      CATransaction.flush()
    }
  }

  /// Empties the shared window after each case; its suite has to run one case at a time.
  struct ClearsSharedTestWindow: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
      testCase == nil ? nil : self
    }

    func provideScope(
      for test: Test, testCase: Test.Case?,
      performing function: @Sendable () async throws -> Void
    ) async throws {
      try await perform(function, thenCleanUp: SharedTestWindow.clear)
    }
  }

  /// Runs `function`, then `cleanUp`, also when `function` throws.
  func perform(
    _ function: @Sendable () async throws -> Void,
    thenCleanUp cleanUp: @MainActor @Sendable () -> Void
  ) async throws {
    do {
      try await function()
    } catch {
      await cleanUp()
      throw error
    }
    await cleanUp()
  }

  /// One player view in the shared window, resized by its frame.
  @MainActor final class OpenPlayer {
    private final class EventLog {
      var events: [RemoteComposeNativePlayerEvent] = []
    }

    private let testCase: HiddenItemCase
    private let log = EventLog()
    private let view: NSView
    private var window: NSWindow { SharedTestWindow.window }

    init(_ testCase: HiddenItemCase, laidOut: Bool = true, data: Data? = nil) throws {
      self.testCase = testCase
      let openingSide =
        testCase.history == .openedWithItemHidden ? testCase.smallSide : testCase.largeSide
      let log = log
      view = try NativeAppKitWindowController.makeView(
        data: data ?? HiddenItemDocument.data(testCase, openingSide: openingSide),
        onEvent: { log.events.append($0) })
      let frame = NSRect(x: 0, y: 0, width: testCase.largeSide, height: testCase.largeSide)
      let container = TopLeftContainer(frame: frame)
      container.addSubview(view)
      SharedTestWindow.window.contentView = container
      if laidOut { resize(openingSide) } else { changeSideWithoutLayout(openingSide) }
    }

    /// Opens a document of its own, at the large side.
    private static func opening(
      measureVersion: Int = NativeSwiftMeasureVersion.compositional,
      _ data: (HiddenItemCase) -> Data
    ) throws -> OpenPlayer {
      let largeFirst = HiddenItemCase(
        container: .collapsibleRow, placement: .containerOfDirectItem, history: .madeSmall,
        measureVersion: measureVersion, roles: .allButtons)
      return try OpenPlayer(largeFirst, data: data(largeFirst))
    }

    static func stateLayout(
      extraButtons: ExtraButtons = .none, fadeDuration: Float? = nil
    ) throws -> OpenPlayer {
      try opening {
        HiddenItemDocument.stateLayoutData(
          $0, extraButtons: extraButtons, fadeDuration: fadeDuration)
      }
    }

    static func conditionalDrawing(isDrawnAtFirst: Bool) throws -> OpenPlayer {
      try opening {
        HiddenItemDocument.conditionalDrawingData($0, isDrawnAtFirst: isDrawnAtFirst)
      }
    }

    /// Whether the component, drawn into a bitmap, has paint at its middle.
    func paintsTheMiddle(ofComponent id: Int) throws -> Bool {
      let component = try #require(view.componentView(withID: id))
      let bitmap = try #require(component.bitmapImageRepForCachingDisplay(in: component.bounds))
      component.cacheDisplay(in: component.bounds, to: bitmap)
      let middle = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
      return middle.alphaComponent > 0
    }

    /// Opened wider than the scrolled content, so the maximum is 0.
    static func stateChosenByTheScrollMaximum() throws -> OpenPlayer {
      let player = try opening(HiddenItemDocument.stateChosenByTheScrollMaximumData)
      player.changeWidthWithoutLayout(HiddenLabelSides.widerThanScrolledContent)
      player.layout()
      return player
    }

    static func buttonNestedUnderVisibility(hiding hidden: Int) throws -> OpenPlayer {
      try opening { HiddenItemDocument.buttonNestedUnderVisibilityData($0, hiding: hidden) }
    }

    /// Measured as version 4, where a FitBox shows its choice whatever the choice's own visibility:
    /// AndroidX `FitBoxLayout.computeSizeOriginal` at 81a15b38f0c7, OVERRIDE_VISIBLE.
    static func fitBox(
      alternativeVisibility: Int, placement: ButtonPlacement
    ) throws -> OpenPlayer {
      let testCase = HiddenItemCase(
        container: .fitBox, placement: placement, history: .madeSmall,
        measureVersion: NativeSwiftMeasureVersion.enforceConstraints, roles: .allButtons)
      return try OpenPlayer(
        testCase,
        data: HiddenItemDocument.fitBoxData(testCase, alternativeVisibility: alternativeVisibility))
    }

    static func groupOfChangingText(child: ChangingChild = .drawnText) throws -> OpenPlayer {
      try opening { HiddenItemDocument.groupOfChangingTextData($0, child: child) }
    }

    static func buttonAndClickArea() throws -> OpenPlayer {
      try opening(HiddenItemDocument.buttonAndClickAreaData)
    }

    /// The host hides or shows the view the player is in.
    func setHostHidden(_ isHidden: Bool) { view.superview?.isHidden = isHidden }

    /// The host does `hiding` to the player view or to the view it is in.
    func apply(_ hiding: HostHiding) {
      switch hiding {
      case .none: break
      case .playerHidden: view.isHidden = true
      case .ancestorHidden: setHostHidden(true)
      case .hiddenAndShownAgain:
        setHostHidden(true)
        setHostHidden(false)
      }
    }

    func changeWidthWithoutLayout(_ width: Int) {
      view.frame = NSRect(x: 0, y: 0, width: width, height: testCase.largeSide)
    }

    /// Asks the newest tree, which is above the one that fades out.
    func displays(component id: Int) -> Bool {
      view.subviews.last?.componentView(withID: id)?.isHiddenOrHasHiddenAncestor == false
    }

    static func mergingGroup(
      _ group: MergingGroup, measureVersion: Int = NativeSwiftMeasureVersion.compositional
    ) throws -> OpenPlayer {
      try opening(measureVersion: measureVersion) { HiddenItemDocument.mergingGroupData($0, group) }
    }

    static func mergingGroup(
      of children: [GroupChild], measureVersion: Int = NativeSwiftMeasureVersion.compositional
    ) throws -> OpenPlayer {
      try opening(measureVersion: measureVersion) {
        HiddenItemDocument.mergingGroupData($0, of: children)
      }
    }

    /// The names of the host actions that replayed clicks, a second apart, run in the middle of a
    /// merging group's overlapping `children`.
    static func actionsOfReplayedClicks(
      _ clickCount: Int, on children: [GroupChild],
      measureVersion: Int = NativeSwiftMeasureVersion.compositional
    ) throws -> [String] {
      let testCase = HiddenItemCase(
        container: .collapsibleRow, placement: .containerOfDirectItem, history: .madeSmall,
        measureVersion: measureVersion, roles: .allButtons)
      let middle = Double(HiddenLabelSides.item / 2)
      let clicks: [[String: Any]] = (0..<clickCount).map { second in
        ["kind": NativeMacInputStep.Kind.click.rawValue, "x": middle, "y": middle, "at": second]
      }
      let frame = try NativeAppKitWindowController.renderFrame(
        data: HiddenItemDocument.mergingGroupData(testCase, of: children), executionLimits: .init(),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: clicks)))
      let actions = try #require(frame.records["host_actions"] as? [[String: Any]])
      return actions.compactMap { $0["name"] as? String }
    }

    /// Returns once the fade has hidden or removed the component and the main queue has had a turn
    /// for what the fade's end queued.
    func waitUntilHidden(_ id: Int) async throws {
      try await waitUntil("component \(id) is hidden") {
        view.layoutSubtreeIfNeeded()
        return view.componentView(withID: id)?.isHiddenOrHasHiddenAncestor ?? true
      }
      await withCheckedContinuation { turn in DispatchQueue.main.async { turn.resume() } }
    }

    func expectDisplayedButton(
      _ element: any NSAccessibilityProtocol, _ label: String, component: Int, action: Int
    ) throws {
      #expect(element.isAccessibilityElement())
      #expect(element.accessibilityLabel() == label)
      #expect(element.accessibilityRole() == .button)
      #expect(element.accessibilityIdentifier() == "rc-native-button-\(component)")
      #expect(element.accessibilityFrame() == (try screenFrame(ofComponent: component)))
      #expect(press(element) == Press(performed: true, actions: [.action(id: action)]))
      #expect(try self.element(labelled: label) === element)
    }

    /// Resizes as `history` says; without its last layout the newest size is only set.
    func live(_ history: ResizeHistory, layingOutTheLastSize: Bool = true) {
      func last(_ side: Int) {
        if layingOutTheLastSize { resize(side) } else { changeSideWithoutLayout(side) }
      }
      switch history {
      case .openedWithItemHidden: break
      case .madeSmall: last(testCase.smallSide)
      case .madeSmallThenLargeAgain:
        resize(testCase.smallSide)
        last(testCase.largeSide)
      }
    }

    /// The button where it stays listed, or else the element of the item to be hidden.
    func elementFromBeforeTheResize() throws -> any NSAccessibilityProtocol {
      try testCase.placement.buttonIsAncestor ? button() : element(labelled: HiddenLabelTexts.extra)
    }

    /// What the kept element and the list answer once the case's history is over.
    func expectAnswers(of kept: any NSAccessibilityProtocol, _ moment: Comment) {
      #expect(kept.isAccessibilityElement() == testCase.keptElementIsAnElement, moment)
      #expect(press(kept) == testCase.expectedPressOfKeptElement, moment)
      #expect(labels() == testCase.expected.labels, moment)
      #expect(pressesOfEveryElement() == testCase.expected.presses, moment)
    }

    func changeSideWithoutLayout(_ side: Int) {
      view.frame = NSRect(x: 0, y: 0, width: side, height: side)
    }

    func layout() {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
    }

    private func resize(_ side: Int) {
      changeSideWithoutLayout(side)
      layout()
    }

    /// The merging button above the container.
    func button() throws -> any NSAccessibilityProtocol {
      try #require(
        elements().first { $0.accessibilityLabel()?.contains(HiddenLabelTexts.always) == true })
    }

    /// The one element beside the next-frame control, where the container is the button.
    func onlyButton() throws -> any NSAccessibilityProtocol {
      let buttons = elements().filter { $0.accessibilityLabel() != HiddenLabelTexts.nextFrame }
      try #require(buttons.count == 1)
      return buttons[0]
    }

    /// The first element with `label`; the empty one finds an element without a label.
    func element(labelled label: String) throws -> any NSAccessibilityProtocol {
      try #require(elements().first { ($0.accessibilityLabel() ?? "") == label })
    }

    func hit(at screenPoint: NSPoint) -> (any NSAccessibilityProtocol)? {
      view.accessibilityHitTest(screenPoint) as? any NSAccessibilityProtocol
    }

    func screenFrame(ofComponent id: Int) throws -> NSRect {
      let component = try #require(view.componentView(withID: id))
      return window.convertToScreen(component.convert(component.bounds, to: nil))
    }

    /// The one of `componentIDs` whose click recognizer takes a pointer press at the middle of `target`,
    /// asked of the recognizers as AppKit does: a window that is not shown recognizes nothing.
    func componentTakingAPointerPress(atTheMiddleOf target: Int, among componentIDs: [Int]) throws
      -> Int?
    {
      let component = try #require(view.componentView(withID: target))
      let middle = NSPoint(x: component.bounds.midX, y: component.bounds.midY)
      let location = component.convert(middle, to: nil)
      let press = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
          pressure: 1))
      let hit = try #require(view.hitTest(component.convert(middle, to: view.superview)))
      let receiver = sequence(first: hit, next: \.superview).first { candidate in
        candidate.gestureRecognizers.contains { recognizer in
          recognizer is NSClickGestureRecognizer
            && recognizer.delegate?.gestureRecognizer?(
              recognizer, shouldAttemptToRecognizeWith: press) ?? true
        }
      }
      guard let receiver else { return nil }

      return componentIDs.first { view.componentView(withID: $0) === receiver }
    }

    func press(_ element: any NSAccessibilityProtocol) -> Press {
      log.events = []
      let performed = element.accessibilityPerformPress()
      return Press(performed: performed, actions: log.events)
    }

    /// Every element VoiceOver can reach, one without a label included.
    private func elements() -> [any NSAccessibilityProtocol] {
      func reachable(from parent: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
        (parent.accessibilityChildren() ?? [])
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .filter { ($0 as? NSView)?.isHiddenOrHasHiddenAncestor != true }
          .flatMap { [$0] + reachable(from: $0) }
      }
      return reachable(from: view)
    }

    func labels() -> [String] { labelsInOrder().sorted() }

    func labelsInOrder() -> [String] { elements().map { $0.accessibilityLabel() ?? "" } }

    /// The presses of every element but the next-frame control, by label.
    func pressesOfEveryElement() -> [String: [Press]] {
      let others = elements().filter { $0.accessibilityLabel() != HiddenLabelTexts.nextFrame }
      let presses = others.map { ($0.accessibilityLabel() ?? "", [press($0)]) }
      return Dictionary(presses, uniquingKeysWith: +)
    }

    /// Changes a width no container depends on; the new frame is not laid out yet.
    func pressNextFrame() throws {
      let control = try element(labelled: HiddenLabelTexts.nextFrame)
      #expect(control.accessibilityPerformPress())
    }

    var showsTheNextFrame: Bool {
      // The witness only sizes, so it has no view: the tree tells how wide it is.
      let tree = NativeAppKitWindowController.layoutTree(of: view)
      let witness = tree.first { $0["id"] as? Int == HiddenLabelIDs.witness }
      return witness?["width"] as? Double == Double(HiddenLabelSides.witnessInNextFrame)
    }

    func showNextFrame() throws {
      try pressNextFrame()
      layout()
      #expect(showsTheNextFrame)
    }
  }
#endif
