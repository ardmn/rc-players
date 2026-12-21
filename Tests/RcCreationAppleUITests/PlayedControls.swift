import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// What a person sees of a document with controls, from the native player. The journey and the
/// observations are the same as `PlayedButtons` in `RcCreationTests`.
enum PlayedControls {
  /// The bytes of a document pinned as line-wrapped base64.
  static func bytes(ofBase64 base64: String) throws -> Data {
    try #require(Data(base64Encoded: base64, options: .ignoreUnknownCharacters))
  }

  /// The shown texts, each shown control's state and the values written, as the document opens,
  /// after every control a person can see is tapped, after the host writes `hostBool` to 1 and to
  /// 0, and after the controls are tapped again.
  static func observations(of document: Data, hostBool: String) throws -> [[String]] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    func seenNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible].contains(node.visibility)
        ? [] : [node] + node.children.flatMap(seenNodes)
    }
    func observation() throws -> [String] {
      let shown = seenNodes(try session.snapshot().root)
      return shown.compactMap(\.text?.value)
        + shown.compactMap { $0.accessibility?.stateDescription }
        + session.writtenNamedValues().map { "\($0.name)=\($0.value)" }
    }
    func tapEveryControl() throws {
      for control in try seenNodes(session.snapshot().root) where control.isClickable {
        _ = try session.click(componentID: control.componentID, timeSeconds: 0)
      }
    }
    var observed = [try observation()]
    try tapEveryControl()
    observed.append(try observation())
    for hostValue in [1, 0] {
      let isAccepted = session.setInteger(hostValue, for: hostBool)
      observed.append(try observation() + ["host write accepted: \(isAccepted)"])
    }
    try tapEveryControl()
    observed.append(try observation())
    return observed
  }
}
