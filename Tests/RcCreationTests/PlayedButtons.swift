import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// What a person sees of a document with buttons, from the native player.
enum PlayedButtons {
  /// The shown texts and the values written, as the document opens, after every button is tapped,
  /// after the host writes `hostBool` to 1 and to 0, and after the buttons are tapped again.
  static func observations(of document: Data, hostBool: String) throws -> [[String]] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    func observation() throws -> [String] {
      try session.shownTexts() + session.writtenNamedValues().map { "\($0.name)=\($0.value)" }
    }
    func tapEveryButton() throws {
      func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
        [node] + node.children.flatMap(flatten)
      }
      for button in try flatten(session.snapshot().root) where button.isClickable {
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
