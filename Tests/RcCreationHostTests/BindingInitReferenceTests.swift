import RcCreation
import Testing

/// A client's unapplied `RemoteBinding<Value>.init` still names main's variable init for every
/// value type, from a module that sees only the public API.
@Suite struct BindingInitReferenceTests {
  @Test func unappliedInitNamesTheVariableInit() {
    let makeBool = RemoteBinding<RemoteBool>.init
    let makeInt = RemoteBinding<RemoteInt>.init
    let makeFloat = RemoteBinding<RemoteFloat>.init
    let makeString = RemoteBinding<RemoteString>.init
    let flag = RemoteVariable("flag", default: false)
    let count = RemoteVariable("count", default: 1)
    let level = RemoteVariable("level", default: 0.5)
    let name = RemoteVariable("name", default: "Home")

    #expect(makeBool(flag).wrappedValue == RemoteBool(flag))
    #expect(makeInt(count).wrappedValue == RemoteInt(count))
    #expect(makeFloat(level).wrappedValue == RemoteFloat(level))
    #expect(makeString(name).wrappedValue == RemoteString(name))
  }
}
