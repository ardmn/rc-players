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
    private var seconds: TimeInterval = 1000

    func now() -> TimeInterval { lock.withLock { seconds } }

    func advance(by interval: TimeInterval) { lock.withLock { seconds += interval } }
  }

  /// A display that refreshes only when a test says so.
  @MainActor final class ManualDisplay: NativeDisplayRefreshing {
    private var onRefresh: (() -> Void)?

    /// Whether the player asks for frames.
    var isRunning: Bool { onRefresh != nil }

    func start(onRefresh: @escaping @MainActor () -> Void) { self.onRefresh = onRefresh }

    func stop() { onRefresh = nil }

    func refresh() { onRefresh?() }
  }

  /// How the target of the animation is set.
  enum AnimationInput: CaseIterable {
    case tap, hostWrite
  }

  /// Where a player is while nobody sees it.
  enum PlayerAbsence: CaseIterable {
    case outsideAWindow, inTheBackground
  }

  /// `InputAnimationDocument` in the player view of an app, on a clock and a display the test moves.
  @MainActor final class InputAnimationPlayer {
    private static let framesPerSecond: TimeInterval = 60
    static let frameSeconds = 1 / framesPerSecond

    let view: RemoteComposeNativePlayerView
    let clock = InputAnimationClock()
    let display = ManualDisplay()
    private let window: UIWindow
    private var reducesMotion: Bool
    private var appliedInputs = 0

    init(_ document: InputAnimationDocument, reducesMotion: Bool = false) async throws {
      self.reducesMotion = reducesMotion
      let side = CGFloat(InputAnimationDocument.side)
      let frame = CGRect(x: 0, y: 0, width: side, height: side)
      view = RemoteComposeNativePlayerView(
        data: document.encoded, resourceResolver: nil, clock: clock,
        onError: { Issue.record("\($0)") })
      window = UIWindow(frame: frame)
      view.displayRefreshes = display
      view.reducesMotion = { [weak self] in self?.reducesMotion ?? false }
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

    private func tapTheButton() async throws {
      let inputsBefore = appliedInputs
      let elements = try #require(view.subviews.lazy.compactMap(\.accessibilityElements).first)
      let button = try #require(elements.lazy.compactMap { $0 as? UIAccessibilityElement }.first)
      try #require(button.accessibilityActivate())
      try await waitUntil("the tap is applied") { appliedInputs > inputsBefore }
      try await settle()
    }

    /// Changes the setting as the system does: the value, then its notification.
    func setReducesMotion(_ isOn: Bool) async throws {
      reducesMotion = isOn
      NotificationCenter.default.post(
        name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
      try await settle()
    }

    /// SwiftPM runs without an app, so the scene notifications are delivered directly.
    func leave(_ absence: PlayerAbsence) {
      switch absence {
      case .outsideAWindow: view.removeFromSuperview()
      case .inTheBackground: view.perform(NSSelectorFromString("sceneDidEnterBackground"))
      }
    }

    func comeBack(from absence: PlayerAbsence) async throws {
      switch absence {
      case .outsideAWindow: window.addSubview(view)
      case .inTheBackground: view.perform(NSSelectorFromString("sceneDidActivate"))
      }
      try await settle()
    }

    // MARK: Time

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

    private func refreshTheDisplay() async throws {
      display.refresh()
      try await settle()
    }

    /// Waits for the engine, which resolves a frame off the main thread, and lays the frame out.
    private func settle() async throws {
      try await waitUntil("the frame is shown") {
        !view.isOpeningDocument && !view.isBusy && !view.hasOutstandingInput
      }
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

    /// The time the clock beside the animation shows.
    var shownClock: String? {
      get throws {
        let texts = try component(InputAnimationDocument.clockTextID).selfAndDescendants
        return texts.lazy.compactMap { ($0 as? UILabel)?.text }.first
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
