#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A player clock that moves only when a test moves it; the player reads it off the main thread.
  final class InputAnimationClock: RemoteComposeNativePlayerClock, @unchecked Sendable {
    private let lock = NSLock()
    /// Far from zero, so that a player reading another clock is caught.
    private var seconds: TimeInterval = firstSeconds
    private static let firstSeconds: TimeInterval = 1000
    /// The wall clock at the clock's first reading; nil for a player that reads none.
    private let firstWallMillis: Int64?

    init(firstWallMillis: Int64? = nil) { self.firstWallMillis = firstWallMillis }

    func now() -> TimeInterval { lock.withLock { seconds } }

    func wallClock() -> NativeSwiftWallClock? {
      firstWallMillis.map {
        let passedMillis = (now() - Self.firstSeconds) * InputTimeReadoutDocument.millisPerSecond
        return NativeSwiftWallClock(epochMillis: $0 + Int64(passedMillis.rounded()))
      }
    }

    func advance(by interval: TimeInterval) { lock.withLock { seconds += interval } }
  }

  /// How the target of the animation is set.
  enum AnimationInput: CaseIterable {
    case tap, hostWrite
  }

  /// Where a player is while nobody sees it.
  enum PlayerAbsence: CaseIterable {
    case outsideAWindow, inTheBackground
  }

  /// `InputAnimationDocument` in the player view of an app, on a clock the test moves.
  @MainActor final class InputAnimationPlayer {
    static let frameSeconds = InputAnimationDocument.frameSeconds

    let view: RemoteComposeNativePlayerView
    let clock: InputAnimationClock
    private let window: UIWindow
    private var appliedInputs = 0
    private var reducesMotion: Bool

    convenience init(
      _ document: InputAnimationDocument, reducesMotion: Bool = false,
      clock: InputAnimationClock = InputAnimationClock(),
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in },
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { Issue.record("\($0)") }
    ) async throws {
      try await self.init(
        data: document.encoded, reducesMotion: reducesMotion, clock: clock,
        executionLimits: executionLimits, onEvent: onEvent, onError: onError)
    }

    /// The player opens with a display link that never fires by itself: `refreshTheDisplay` does.
    init(
      data: Data, reducesMotion: Bool = false, clock: InputAnimationClock = InputAnimationClock(),
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      onEvent: @escaping (RemoteComposeNativePlayerEvent) -> Void = { _ in },
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { Issue.record("\($0)") }
    ) async throws {
      self.reducesMotion = reducesMotion
      self.clock = clock
      let side = CGFloat(InputAnimationDocument.side)
      let frame = CGRect(x: 0, y: 0, width: side, height: side)
      view = RemoteComposeNativePlayerView(
        data: data, executionLimits: executionLimits, resourceResolver: nil,
        clock: clock, onEvent: onEvent, onError: onError)
      window = UIWindow(frame: frame)
      view.isReduceMotionEnabled = { [weak self] in self?.reducesMotion ?? reducesMotion }
      view.makeDisplayLink = { target, selector in
        let link = CADisplayLink(target: target, selector: selector)
        link.isPaused = true
        return link
      }
      view.onInputApplied = { [weak self] _ in self?.appliedInputs += 1 }
      view.frame = frame
      window.addSubview(view)
      window.isHidden = false
      try await settle()
    }

    // MARK: Inputs

    /// Sets the animation's target to `InputAnimationDocument.target`.
    func send(_ input: AnimationInput) async throws {
      switch input {
      case .tap: try await tapTheButton()
      case .hostWrite: try await writeTarget(InputAnimationDocument.target)
      }
    }

    func writeTarget(_ target: Float) async throws {
      try #require(await view.setFloat(target, for: InputAnimationDocument.targetName))
      try await settle()
    }

    /// A write that no animation reads.
    func writeOther(_ number: Float) async throws {
      try #require(await view.setFloat(number, for: InputAnimationDocument.otherName))
      try await settle()
    }

    /// Queues what sets the target, without giving the player a turn.
    func queue(_ input: AnimationInput) throws {
      let queued: NativePlayerEngine.Input =
        switch input {
        case .tap: .gesture(.tap, componentID: InputAnimationDocument.buttonID, sample: nil)
        case .hostWrite:
          .setNamed(
            InputAnimationDocument.targetName, value: .float(InputAnimationDocument.target))
        }
      try #require(view.enqueueForTesting(queued))
    }

    /// Queues writes that no animation reads, without giving the player a turn.
    func queueOthers(_ numbers: [Float]) throws {
      for number in numbers {
        let write = NativePlayerEngine.Input.setNamed(
          InputAnimationDocument.otherName, value: .float(number))
        try #require(view.enqueueForTesting(write))
      }
    }

    private func tapTheButton() async throws {
      let inputsBefore = appliedInputs
      let elements = try #require(view.subviews.lazy.compactMap(\.accessibilityElements).first)
      let button = try #require(elements.lazy.compactMap { $0 as? UIAccessibilityElement }.first)
      try #require(button.accessibilityActivate())
      try await waitUntil("the tap is applied") { appliedInputs > inputsBefore }
      try await settle()
    }

    /// SwiftPM runs without an app, so the scene notifications are delivered directly.
    func leave(_ absence: PlayerAbsence) {
      switch absence {
      case .outsideAWindow: view.removeFromSuperview()
      case .inTheBackground: view.perform(NSSelectorFromString("sceneDidEnterBackground"))
      }
    }

    /// - Parameter waiting: false looks at the player before it did any work.
    func comeBack(from absence: PlayerAbsence, waiting: Bool = true) async throws {
      switch absence {
      case .outsideAWindow: window.addSubview(view)
      case .inTheBackground: view.perform(NSSelectorFromString("sceneDidActivate"))
      }
      if waiting { try await settle() }
    }

    /// Changes the setting of the system, which tells the player.
    func setReducesMotion(_ isOn: Bool) async throws {
      reducesMotion = isOn
      NotificationCenter.default.post(
        name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
      try await settle()
    }

    // MARK: Time

    /// A frame the host asks for, at a time of the document.
    func renderFrame(at seconds: TimeInterval) async throws {
      view.renderFrame(at: seconds)
      try await settle()
    }

    /// Moves the clock at once: for a player that has nothing to draw meanwhile.
    func stand(for seconds: TimeInterval) async throws {
      clock.advance(by: seconds)
      try await refreshTheDisplay()
    }

    /// Plays `count` display frames and returns the value shown on each.
    @discardableResult
    func playFrames(_ count: Int) async throws -> [Double] {
      var values: [Double] = []
      for _ in 0..<count {
        clock.advance(by: Self.frameSeconds)
        try await refreshTheDisplay()
        values.append(try shownValue)
      }
      return values
    }

    /// Whether the player asks for frames.
    var asksForFrames: Bool { view.displayLink != nil }

    /// One refresh of the display, which reaches only a player that asks for frames.
    func refreshTheDisplay() async throws {
      if asksForFrames { view.displayLinkDidFire() }
      try await settle()
    }

    var isSettled: Bool {
      !view.isOpeningDocument && !view.isBusy && !view.hasOutstandingInput
    }

    /// Waits for the engine, which resolves a frame off the main thread, and lays the frame out.
    func settle() async throws {
      try await waitUntil("the frame is shown") { isSettled }
      view.layoutIfNeeded()
    }

    // MARK: What it shows

    /// The animated value, as the width of its box.
    var shownValue: Double {
      get throws {
        let ruler = try width(of: InputAnimationDocument.rulerBoxID)
        let animated = try width(of: InputAnimationDocument.animatedBoxID)
        return Double(animated / ruler) * Double(InputAnimationDocument.target)
      }
    }

    /// The number beside the animation, to a thousandth: the clock or the steps so far.
    var shownNeighbour: Double {
      get throws {
        let texts = try component(InputAnimationDocument.neighbourTextID).selfAndDescendants
        let label = try #require(texts.lazy.compactMap { $0 as? UILabel }.first)
        let digits = try #require(label.text).trimmingCharacters(in: .whitespaces)
        return try #require(Double(digits))
      }
    }

    private func width(of componentID: Int) throws -> CGFloat {
      try component(componentID).frame.width
    }

    private func component(_ id: Int) throws -> UIView {
      let root = view.selfAndDescendants.lazy.compactMap { $0 as? NativeComponentView }.first
      return try #require(root?.descendant(withID: id))
    }
  }
#endif
