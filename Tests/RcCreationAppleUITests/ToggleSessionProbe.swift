import Foundation
import RcCreation
import RcNativePlayerCore

/// A document played by the native session and read the way a user sees it: the toggles on
/// screen, in order, each as "title: On" or "title: Off", and taps on a control by its title.
struct ToggleSessionProbe {
  let session: NativeSwiftDocumentSession

  init(_ document: RemoteDocument) throws {
    session = try NativeSwiftDocumentSession.open(data: try document.encodedData())
  }

  /// The shown tappable controls, top to bottom, with their state: `["Wi-Fi: On", "Add: ?"]`.
  func controls() throws -> [String] {
    try shownControls().map { toggle in
      "\(title(of: toggle) ?? "?"): \(toggle.accessibility?.stateDescription ?? "?")"
    }
  }

  /// The shown text runs, top to bottom.
  func texts() throws -> [String] {
    try shownNodes(session.snapshot().root).compactMap(\.text?.value)
  }

  /// Taps the `occurrence`th shown control titled `title`, counting from 0: its accessibility
  /// label, or the first text inside it.
  func tap(_ title: String, occurrence: Int = 0) throws {
    let matches = try shownControls().filter { self.title(of: $0) == title }
    guard matches.indices.contains(occurrence) else {
      throw ProbeError.noToggle(title: title, occurrence: occurrence)
    }
    _ = try session.click(componentID: matches[occurrence].componentID, timeSeconds: 0)
  }

  enum ProbeError: Error { case noToggle(title: String, occurrence: Int) }

  /// What VoiceOver reads first for `control`: its accessibility label, or the first text inside.
  private func title(of control: NativeSwiftNodeSnapshot) -> String? {
    control.accessibility?.contentDescription
      ?? shownNodes(control).lazy.compactMap(\.text?.value).first
  }

  private func shownControls() throws -> [NativeSwiftNodeSnapshot] {
    try shownNodes(session.snapshot().root).filter(\.isClickable)
  }

  private func shownNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    guard node.visibility == NativeSwiftVisibility.visible else { return [] }
    return [node] + node.children.flatMap(shownNodes)
  }
}
