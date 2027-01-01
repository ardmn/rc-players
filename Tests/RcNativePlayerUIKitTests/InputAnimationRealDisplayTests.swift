#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The whole path once with the display link of the simulator; only the clock is the test's.
  @MainActor @Suite struct InputAnimationRealDisplayTests {
    /// One hundredth of the way: enough for pixel rounding, far from the start and the target.
    private static let tolerance: CGFloat = 1

    @Test func anInputAfterAPausePlaysItsAnimationOnTheRealDisplay() async throws {
      let clock = InputAnimationClock()
      let side = CGFloat(InputAnimationDocument.side)
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: side, height: side))
      let view = RemoteComposeNativePlayerView(
        data: InputAnimationDocument(.tween).encoded, resourceResolver: nil, clock: clock,
        onError: { Issue.record("\($0)") })
      view.isReduceMotionEnabled = { false }
      view.frame = window.bounds
      window.addSubview(view)
      window.isHidden = false
      try await waitUntil("the document opens") { !view.isOpeningDocument && !view.isBusy }
      let start = CGFloat(InputAnimationDocument.start)
      let target = CGFloat(InputAnimationDocument.target)
      let halfway = TimeInterval(InputAnimationDocument.tweenSeconds) / 2

      clock.advance(by: 5)
      try #require(
        await view.setFloat(InputAnimationDocument.target, for: InputAnimationDocument.targetName))
      try await waitUntil("the write is drawn") { !view.isBusy }
      try #require(shows(start, in: view))
      clock.advance(by: halfway)
      try await waitUntil("the middle is shown") { shows((start + target) / 2, in: view) }
      clock.advance(by: halfway)
      try await waitUntil("the target is shown") { shows(target, in: view) }
    }

    private func shows(_ width: CGFloat, in view: UIView) -> Bool {
      view.layoutIfNeeded()
      let root = view.selfAndDescendants.lazy.compactMap { $0 as? NativeComponentView }.first
      let box = root?.descendant(withID: InputAnimationDocument.animatedBoxID)
      let ruler = root?.descendant(withID: InputAnimationDocument.rulerBoxID)
      guard let box, let ruler else { return false }
      let shown = box.frame.width / ruler.frame.width * CGFloat(InputAnimationDocument.target)
      return abs(shown - width) <= Self.tolerance
    }
  }
#endif
