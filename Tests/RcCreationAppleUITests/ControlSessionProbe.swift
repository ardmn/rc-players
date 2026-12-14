import Foundation
import RcCreation
import RcNativePlayerCore

/// A document played by the native session and read the way a user sees it: the tappable controls
/// on screen, in order, each as "title: state", and taps on a control by its title.
struct ControlSessionProbe {
  let session: NativeSwiftDocumentSession

  init(_ document: RemoteDocument) throws {
    session = try NativeSwiftDocumentSession.open(data: try document.encodedData())
  }

  /// The shown tappable controls, top to bottom, with their state: `["Wi-Fi: On", "Add: ?"]`.
  func controls() throws -> [String] {
    try shownControls().map { control in
      "\(title(of: control) ?? "?"): \(control.accessibility?.stateDescription ?? "?")"
    }
  }

  /// The shown text runs, top to bottom.
  func texts() throws -> [String] {
    try session.snapshot().root.shownNodes.compactMap(\.text?.value)
  }

  /// Taps the `occurrence`th shown control titled `title`, counting from 0: its accessibility
  /// label, or the first text inside it.
  func tap(_ title: String, occurrence: Int = 0) throws {
    let matches = try shownControls().filter { self.title(of: $0) == title }
    guard matches.indices.contains(occurrence) else {
      throw ProbeError.noControl(title: title, occurrence: occurrence)
    }
    _ = try session.click(componentID: matches[occurrence].componentID, timeSeconds: 0)
  }

  enum ProbeError: Error { case noControl(title: String, occurrence: Int) }

  /// What VoiceOver reads first for `control`: its accessibility label, or the first text inside.
  private func title(of control: NativeSwiftNodeSnapshot) -> String? {
    control.accessibility?.contentDescription
      ?? control.shownNodes.lazy.compactMap(\.text?.value).first
  }

  private func shownControls() throws -> [NativeSwiftNodeSnapshot] {
    try session.snapshot().root.shownNodes.filter(\.isClickable)
  }
}

extension NativeSwiftNodeSnapshot {
  /// This node and its descendants that are drawn, in document order; an invisible or gone node
  /// hides its subtree.
  var shownNodes: [NativeSwiftNodeSnapshot] {
    visibility == NativeSwiftVisibility.visible ? [self] + children.flatMap(\.shownNodes) : []
  }
}

extension RemoteDocument {
  /// A phone-width screen tall enough for the few rows each state test builds.
  static func stateTestScreen(@RemoteViewBuilder content: () -> some RemoteView) -> RemoteDocument {
    RemoteDocument(width: stateTestScreenWidth, height: stateTestScreenHeight, content: content)
  }

  /// The narrowest iPhone width, in points.
  static let stateTestScreenWidth = 320.0
  /// Room for the tallest screen the suite builds: three rows and a few texts.
  static let stateTestScreenHeight = 300.0
}
