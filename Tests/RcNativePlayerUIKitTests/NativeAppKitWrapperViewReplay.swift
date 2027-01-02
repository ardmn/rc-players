#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension PressKind {
    /// The replay step of this press.
    fileprivate var replayStep: String {
      switch self {
      case .tap: "click"
      case .longPress: "longPress"
      case .doubleTap: "doubleClick"
      }
    }
  }

  extension WrapperPlayer {
    /// The tree a host reads from this player.
    func tree() throws -> [Int: DrawnComponent] {
      view.layoutSubtreeIfNeeded()
      return try DrawnComponent.reading(NativeAppKitWindowController.layoutTree(of: view))
    }
  }

  /// Where the replayed frame's tree puts a component, and whether it is gone there.
  struct DrawnComponent: Equatable {
    let frame: CGRect
    let isGone: Bool

    /// The components of a player's tree by id.
    static func reading(_ tree: [[String: Any]]) throws -> [Int: DrawnComponent] {
      let drawn = try tree.map { entry in
        let number = { (key: String) in try #require(entry[key] as? Double) }
        let componentFrame = try CGRect(
          x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        let component = DrawnComponent(
          frame: componentFrame, isGone: try #require(entry["isGone"] as? Bool))
        return (try #require(entry["id"] as? Int), component)
      }
      return Dictionary(drawn, uniquingKeysWith: { first, _ in first })
    }
  }

  /// One frame of the replay, which plays the input steps and then captures the document.
  struct WrapperReplay {
    let picture: WrapperPicture
    /// The components of the drawn tree by id.
    let components: [Int: DrawnComponent]
    private let values: [String: Any]

    /// Presses `kind` at `point`, or nothing, then captures `document`.
    @MainActor static func pressing(
      _ kind: PressKind, at point: CGPoint, in document: WrapperDocument
    ) throws -> WrapperReplay {
      try WrapperReplay(document, steps: [pressStep(kind, at: point, seconds: 0)], timeSeconds: 1)
    }

    static func pressStep(
      _ kind: PressKind = .tap, at point: CGPoint, seconds: TimeInterval
    ) -> [String: Any] {
      ["kind": kind.replayStep, "x": point.x, "y": point.y, "at": seconds]
    }

    @MainActor init(
      _ document: WrapperDocument, steps: [[String: Any]] = [], timeSeconds: TimeInterval,
      firstPaintTime: TimeInterval? = nil
    ) throws {
      // Each capture opens a window, which WindowServer keeps until the flush.
      defer { CATransaction.flush() }
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, timeSeconds: timeSeconds,
        executionLimits: .init(),
        values: NativeMacValueRequest(
          floats: [WrapperVariables.scrollPosition, WrapperVariables.measuredValue].map {
            String($0)
          },
          integers: document.integers.keys.map(String.init)),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)),
        firstPaintTime: firstPaintTime)
      let bitmap = try #require(NSBitmapImageRep(data: frame.png))
      picture = try WrapperPicture(
        try #require(bitmap.cgImage), pointsWide: CGFloat(WrapperDocument.side))
      values = try #require(frame.values)
      components = try DrawnComponent.reading(frame.tree)
    }

    var scrollPosition: Double? { float(WrapperVariables.scrollPosition) }

    /// What the document reads of its measured component.
    var measuredValue: Double? { float(WrapperVariables.measuredValue) }

    private func float(_ variable: Int) -> Double? {
      let floats = values["floats"] as? [String: Any]
      return (floats?[String(variable)] as? NSNumber)?.doubleValue
    }

    /// Whether the click of `componentID` has run and written its variable.
    func hasPressed(_ componentID: Int) -> Bool {
      integer(WrapperVariables.pressed(componentID)) == 1
    }

    /// What the document's integer `variable` holds once the steps have run.
    func integer(_ variable: Int) -> Int? {
      (values["integers"] as? [String: Int])?[String(variable)]
    }
  }
#endif
