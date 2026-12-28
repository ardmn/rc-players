#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import Foundation
#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

public enum NativeMacCompatibility: String, CaseIterable, Identifiable, Sendable {
  case compatible
  case strict

  public var id: Self { self }
  public var title: String { self == .compatible ? "Compatible" : "Strict" }
  public var detail: String {
    switch self {
    case .compatible: "Render the supported pure-Swift profile."
    case .strict: "Refuse documents outside the supported pure-Swift profile."
    }
  }

  var nativePolicy: RemoteComposeNativePlayerCompatibilityPolicy {
    self == .compatible ? .compatible : .strict
  }
}

public struct NativeMacPolicyReport: Equatable, Sendable {
  public let diagnostics: RemoteComposeNativePlayerDiagnostics
  let budget: NativeFrameBudget
}

public enum NativeMacPolicy {
  public static func validateDocument(_ data: Data) throws {
    try validateDocument(data, executionLimits: .init())
  }

  @_disfavoredOverload
  public static func validateDocument(
    _ data: Data, executionLimits: RemoteComposeNativeExecutionLimits = .init()
  ) throws {
    let maximum = min(executionLimits.maximumDocumentBytes, Int(Int32.max))
    guard data.count <= maximum else {
      throw RemoteComposeNativeLimitError.documentTooLarge(actual: data.count, maximum: maximum)
    }
  }

  public static func evaluate(
    _ snapshot: NativeSwiftDocumentSnapshot, compatibility: NativeMacCompatibility
  ) throws -> NativeMacPolicyReport {
    try evaluate(snapshot, compatibility: compatibility, executionLimits: .init())
  }

  @_disfavoredOverload
  public static func evaluate(
    _ snapshot: NativeSwiftDocumentSnapshot,
    compatibility: NativeMacCompatibility,
    executionLimits: RemoteComposeNativeExecutionLimits = .init()
  ) throws -> NativeMacPolicyReport {
    try validateImages(snapshot.images)
    let budget = try validateSnapshot(snapshot, executionLimits: executionLimits)
    let diagnostics = RemoteComposeNativePlayerDiagnostics(
      issues: [], unsupportedOpcodes: [], notes: [])
    guard
      RemoteComposeNativeCompatibilityDecision.shouldRender(
        policy: compatibility.nativePolicy, diagnostics: diagnostics)
    else { throw RemoteComposeNativePlayerError.incompatible(diagnostics) }
    return NativeMacPolicyReport(diagnostics: diagnostics, budget: budget)
  }

  private static func validateImages(_ images: [NativeSwiftImageResourceSnapshot]) throws {
    guard images.count <= 32 else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "Too many embedded images")
    }
    var totalBytes = 0
    var ids = Set<Int>()
    for image in images {
      guard ids.insert(image.id).inserted else {
        throw NativeSwiftCoreError.malformed(offset: 0, reason: "Duplicate image \(image.id)")
      }
      guard image.data.count <= 8 * 1_024 * 1_024 else {
        throw NativeSwiftCoreError.malformed(offset: 0, reason: "Image \(image.id) is too large")
      }
      let (nextTotal, overflowed) = totalBytes.addingReportingOverflow(image.data.count)
      guard !overflowed, nextTotal <= 24 * 1_024 * 1_024 else {
        throw NativeSwiftCoreError.malformed(offset: 0, reason: "Embedded images are too large")
      }
      totalBytes = nextTotal
      let (pixels, pixelOverflowed) = image.width.multipliedReportingOverflow(by: image.height)
      guard
        image.width > 0, image.height > 0, image.width <= 4_096, image.height <= 4_096,
        !pixelOverflowed, pixels <= 16_777_216
      else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "Image \(image.id) dimensions are unsafe")
      }
      // `ENCODING_EMPTY` is `createBitmap(width, height)`: a blank bitmap a `DrawToBitmap` draws
      // into, carrying no bytes to decode or fetch.
      guard
        [
          NativeSwiftBitmapEncoding.inline, NativeSwiftBitmapEncoding.url,
          NativeSwiftBitmapEncoding.file, NativeSwiftBitmapEncoding.empty,
        ].contains(image.encoding)
      else {
        throw NativeSwiftCoreError.unsupported(
          opcode: NativeSwiftWireOpcode.dataBitmap, offset: 0,
          reason: "unsupported AppKit image encoding \(image.encoding)")
      }
    }
  }

  static func validate(
    events: [NativeSwiftEvent], against report: NativeMacPolicyReport,
    executionLimits: RemoteComposeNativeExecutionLimits
  ) throws {
    var budget = report.budget
    for event in events {
      let strings: [String?]
      switch event {
      case .namedAction(let name, let value):
        let text: String?
        if case .text(let value) = value { text = value } else { text = nil }
        strings = [name, text]
      case .actionWithMetadata(_, let metadata):
        strings = [metadata]
      case .action, .haptic, .playSound:
        strings = []
      }
      try budget.recordEvent(strings: strings, limits: executionLimits)
    }
  }

  private static func validateSnapshot(
    _ snapshot: NativeSwiftDocumentSnapshot,
    executionLimits: RemoteComposeNativeExecutionLimits
  ) throws -> NativeFrameBudget {
    var budget = NativeFrameBudget(hostStrings: snapshot.hostStrings)
    try budget.validateDocumentDimensions(
      [Double(snapshot.width), Double(snapshot.height)], limits: executionLimits)
    var pending: [(NativeSwiftNodeSnapshot, Int)] = [(snapshot.root, 1)]
    while let (node, depth) = pending.popLast() {
      try budget.recordNode(depth: depth, limits: executionLimits)
      try budget.recordStrings(
        [
          node.text?.value, node.custom?.config, node.accessibility?.contentDescription,
          node.accessibility?.text, node.accessibility?.stateDescription,
        ], limits: executionLimits)
      try budget.validateNumbers(
        [
          node.widthValue, node.heightValue, node.padding.left, node.padding.top,
          node.padding.right, node.padding.bottom, node.minimumWidth, node.maximumWidth,
          node.minimumHeight, node.maximumHeight, node.cornerRadius,
          node.spacing,
        ].map(Double.init), componentID: node.componentID, field: "layout",
        limits: executionLimits)
      for command in node.commands {
        try budget.recordCommand(
          pathElementCount: command.path.count, strings: command.typesetStrings,
          limits: executionLimits)
        try budget.validateNumbers(
          command.geometryValues.map(Double.init), componentID: node.componentID,
          field: "draw geometry",
          limits: executionLimits)
        try budget.validateNumbers(
          ([command.alpha, command.strokeWidth] + command.typesetTextSizes).map(Double.init),
          componentID: node.componentID,
          field: "paint", limits: executionLimits)
        for element in command.path {
          try budget.validateNumbers(
            element.values.map(Double.init), componentID: node.componentID, field: "path",
            limits: executionLimits)
        }
      }
      pending.append(contentsOf: node.children.map { ($0, depth + 1) })
    }
    return budget
  }
}

/// How the shared accessibility policy reads on AppKit: the role, subrole and identifier each
/// element kind announces, and whether a node publishes an element at all. Kept apart from the
/// views so it is testable without a window.
enum NativeAppKitAccessibility {
  static func role(for state: NativeAccessibilityState) -> NSAccessibility.Role {
    switch state.elementKind {
    case .button: return .button
    case .checkbox, .toggle: return .checkBox
    case .radioButton, .tab: return .radioButton
    case .dropdownList, .picker: return .popUpButton
    case .image: return state.isClickable ? .button : .image
    case .carousel: return state.isClickable ? .button : .group
    case .generic: return state.isClickable ? .button : .staticText
    }
  }

  /// Whether `role(for:)` stays as it is, whatever else a merging element takes from its descendants.
  static func hasSettledRole(_ state: NativeAccessibilityState) -> Bool {
    switch state.mergeRole {
    case nil: false
    case .image, .carousel: state.isClickable
    default: true
    }
  }

  /// A toggle is a switch-styled checkbox and a tab a tab-styled radio button, as AppKit's own
  /// `NSSwitch` and `NSTabView` report them.
  static func subrole(for kind: NativeAccessibilityElementKind) -> NSAccessibility.Subrole? {
    switch kind {
    case .toggle: return NSAccessibility.Subrole(rawValue: "AXSwitch")
    case .tab: return NSAccessibility.Subrole(rawValue: "AXTabButton")
    case .button, .checkbox, .radioButton, .image, .dropdownList, .picker, .carousel, .generic:
      return nil
    }
  }

  // Each answer with the point where its read of a merging element's descendants may stop.
  static func role<Node: NativeAccessibilityNode>(of node: Node) -> NSAccessibility.Role? {
    node.semanticAnswer(role(for:), until: hasSettledRole)
  }

  static func subrole<Node: NativeAccessibilityNode>(of node: Node) -> NSAccessibility.Subrole? {
    node.semanticAnswer({ subrole(for: $0.elementKind) }, until: { $0.mergeRole != nil }) ?? nil
  }

  static func value<Node: NativeAccessibilityNode>(of node: Node) -> String? {
    node.semanticAnswer(\.stateDescription, until: { $0.stateDescription != nil }) ?? nil
  }

  static func isEnabled<Node: NativeAccessibilityNode>(_ node: Node) -> Bool {
    node.semanticAnswer(\.isEnabled, until: { !$0.isEnabled }) == true
  }

  static func identifier<Node: NativeAccessibilityNode>(of node: Node) -> String? {
    node.semanticAnswer(
      { identifier(for: $0, componentID: node.semanticComponentID) },
      until: { $0.mergeRole != nil })
  }

  /// The same identifier the UIKit host gives the node's element, e.g. `rc-native-button-12`.
  static func identifier(
    for state: NativeAccessibilityState, componentID: Int
  ) -> String {
    "rc-native-\(String(describing: state.elementKind))-\(componentID)"
  }

  /// Whether the node's element is worth announcing — the UIKit host's rule: it has a state,
  /// an action, or a role beyond a plain container. A label, dearer to find, is asked apart.
  static func publishes(_ state: NativeAccessibilityState) -> Bool {
    if state.stateDescription != nil { return true }
    if state.isClickable || !state.isEnabled { return true }
    switch state.elementKind {
    case .button, .checkbox, .toggle, .radioButton, .tab, .image, .dropdownList: return true
    case .picker, .carousel, .generic: return false
    }
  }

  static func publishes<Node: NativeAccessibilityNode>(of node: Node) -> Bool {
    node.semanticAnswer(publishes(_:), until: publishes(_:)) == true
  }
}
#endif
