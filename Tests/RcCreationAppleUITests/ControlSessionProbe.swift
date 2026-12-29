import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// A document played by the native session and read as a user sees it: the shown texts, the
/// tappable controls in order, each as "title: state", and taps on a control by its title.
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
    try session.snapshot().root.shownTexts
  }

  /// Taps the first shown control titled `title`.
  func tap(_ title: String) throws {
    guard let control = try shownControls().first(where: { self.title(of: $0) == title }) else {
      throw ProbeError.noControl(title: title)
    }
    _ = try session.click(componentID: control.componentID, timeSeconds: 0)
  }

  /// Taps the innermost of the nested controls titled `title`.
  func tapInnermost(_ title: String) throws {
    guard let control = try shownControls().last(where: { self.title(of: $0) == title }) else {
      throw ProbeError.noControl(title: title)
    }
    _ = try session.click(componentID: control.componentID, timeSeconds: 0)
  }

  enum ProbeError: Error { case noControl(title: String) }

  /// What VoiceOver reads first for `control`: its accessibility label, or the first text inside.
  private func title(of control: NativeSwiftNodeSnapshot) -> String? {
    control.accessibility?.contentDescription
      ?? control.shownNodes.lazy.compactMap(\.text?.value).first
  }

  private func shownControls() throws -> [NativeSwiftNodeSnapshot] {
    try session.snapshot().root.shownNodes.filter(\.isClickable)
  }
}

extension RemoteDocument {
  /// A phone-width screen tall enough for the few rows each state test builds.
  static func stateTestScreen(@RemoteViewBuilder content: () -> some RemoteView) -> RemoteDocument {
    RemoteDocument(width: stateTestScreenWidth, height: stateTestScreenHeight, content: content)
  }

  /// The narrowest iPhone width, in points.
  static let stateTestScreenWidth = 320.0
  /// Room for the tallest screen the suite builds: four rows and a few texts.
  static let stateTestScreenHeight = 300.0
}
