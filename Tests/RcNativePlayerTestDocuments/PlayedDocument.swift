import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// What a person sees of a document with buttons or controls, from the native player.
public enum PlayedDocument {
  /// The shown texts, each shown button's or control's state and the values written, as the document opens,
  /// after every button a person can see is tapped, after the host writes `hostBool` to 1 and to
  /// 0, and after the buttons are tapped again.
  public static func observations(of document: Data, hostBool: String) throws -> [[String]] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    func seenNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible].contains(node.visibility)
        ? [] : [node] + node.children.flatMap(seenNodes)
    }
    func observation() throws -> [String] {
      let shown = try seenNodes(session.snapshot().root)
      return shown.compactMap(\.text?.value)
        + shown.compactMap { $0.accessibility?.stateDescription }
        + session.writtenNamedValues().map { "\($0.name)=\($0.value)" }
    }
    func tapEveryButton() throws {
      for button in try seenNodes(session.snapshot().root) where button.isClickable {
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
