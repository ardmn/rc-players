import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// What a person sees of a document with buttons, from the native player. The journey and the
/// observations are the same as `PlayedControls` in `RcCreationAppleUITests`.
enum PlayedButtons {
  /// The shown texts, each shown button's state and the values written, as the document opens,
  /// after every button a person can see is tapped, after the host writes `hostBool` to 1 and to
  /// 0, and after the buttons are tapped again.
  static func observations(of document: Data, hostBool: String) throws -> [[String]] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    func shownNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      node.visibility == NativeSwiftVisibility.gone
        ? [] : [node] + node.children.flatMap(shownNodes)
    }
    func observation() throws -> [String] {
      let shown = try shownNodes(session.snapshot().root)
      return shown.compactMap(\.text?.value)
        + shown.compactMap { $0.accessibility?.stateDescription }
        + session.writtenNamedValues().map { "\($0.name)=\($0.value)" }
    }
    func tapEveryButton() throws {
      for button in try shownNodes(session.snapshot().root)
      where button.isClickable && button.visibility != NativeSwiftVisibility.invisible {
        _ = try session.click(componentID: button.componentID, timeSeconds: 0)
      }
    }
    var observed = [try observation()]
    try tapEveryButton()
    observed.append(try observation())
    for hostValue in [1, 0] {
      let isAccepted = session.setInteger(hostValue, for: hostBool)
      observed.append(try observation() + ["host write accepted: \(isAccepted)"])
    }
    try tapEveryButton()
    observed.append(try observation())
    return observed
  }
}
