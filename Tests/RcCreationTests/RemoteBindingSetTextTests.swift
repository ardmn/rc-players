import Testing

@testable import RcCreation

private let hostStatus = RemoteVariable("status", default: "idle")
private let hostCount = RemoteVariable("count", default: 3)

/// A binding to a host variable writes a computed text as the variable's own setter does.
@Suite struct RemoteBindingSetTextTests {
  private func bytes(of action: RemoteAction) throws -> [UInt8] {
    try RemoteDocument(width: 100, height: 100) { RemoteText("Tap").onTapGesture(action) }.encode()
  }

  @Test(arguments: [RemoteString("Done"), "Count \(hostCount)", "\(hostStatus)!"])
  func aVariableBindingWritesWhatTheVariableSetterWrites(text: RemoteString) throws {
    let throughBinding = RemoteBinding(hostStatus).set(toText: text)
    let throughVariable = RemoteAction.set(hostStatus, toText: text)

    #expect(throughBinding == throughVariable)
    #expect(try bytes(of: throughBinding) == bytes(of: throughVariable))
  }
}
