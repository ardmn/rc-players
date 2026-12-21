import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// What a person sees of a document with buttons or controls, from the native player.
public enum PlayedDocument {
  /// The shown texts, each shown button's or control's state and the values written, as the
  /// document opens, after every button a person can see is tapped, after the host writes
  /// `hostBool` to 1 and to 0, and after the buttons are tapped again.
  public static func observations(of document: Data, hostBool: String) throws -> [[String]] {
    try play(document, hostBool: hostBool) { session, shown, isHostWriteAccepted in
      shown.compactMap(\.text?.value)
        + shown.compactMap { $0.accessibility?.stateDescription }
        + session.writtenNamedValues().map { "\($0.name)=\($0.value)" }
        + (isHostWriteAccepted.map { ["host write accepted: \($0)"] } ?? [])
    }
  }

  /// The values written once the same journey as `observations` has played, by name.
  @_spi(RemoteComposeController)
  public static func writtenValues(of document: Data, hostBool: String) throws
    -> [String: NativeSwiftNamedValue]
  {
    let finalWrites = try play(document, hostBool: hostBool) { session, _, _ in
      session.writtenNamedValues()
    }.last
    return Dictionary(
      (finalWrites ?? []).map { ($0.name, $0.value) }, uniquingKeysWith: { _, latest in latest })
  }

  /// The texts shown after the host writes each of `integers` and `floats` by name.
  public static func shownTexts(
    of document: Data, integers: [String: Int] = [:], floats: [String: Float] = [:]
  ) throws -> [String] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    for (name, value) in integers.sorted(by: { $0.key < $1.key })
    where !session.setInteger(value, for: name) {
      throw HostWriteRefused(name: name)
    }
    for (name, value) in floats.sorted(by: { $0.key < $1.key })
    where !session.setFloat(value, for: name) {
      throw HostWriteRefused(name: name)
    }
    return try shownNodes(session.snapshot().root).compactMap(\.text?.value)
  }

  /// `node` and its descendants a person can see: those not under a gone or invisible node.
  private static func shownNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible].contains(node.visibility)
      ? [] : [node] + node.children.flatMap(shownNodes)
  }

  private struct HostWriteRefused: Error {
    let name: String
  }

  private static func play<Observation>(
    _ document: Data, hostBool: String,
    observe: (NativeSwiftDocumentSession, [NativeSwiftNodeSnapshot], Bool?) -> Observation
  ) throws -> [Observation] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    let seenNodes = shownNodes
    func observation(isHostWriteAccepted: Bool? = nil) throws -> Observation {
      observe(session, try seenNodes(session.snapshot().root), isHostWriteAccepted)
    }
    func tapEveryButton() throws {
      var tappedIDs: Set<Int> = []
      while let button = try seenNodes(session.snapshot().root).first(where: {
        $0.isClickable && !tappedIDs.contains($0.componentID)
      }) {
        tappedIDs.insert(button.componentID)
        _ = try session.click(componentID: button.componentID, timeSeconds: 0)
      }
    }
    var observed = [try observation()]
    try tapEveryButton()
    observed.append(try observation())
    for hostValue in [1, 0] {
      let isAccepted = session.setInteger(hostValue, for: hostBool)
      observed.append(try observation(isHostWriteAccepted: isAccepted))
    }
    try tapEveryButton()
    observed.append(try observation())
    return observed
  }
}
