import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// AndroidX bounds a host's overrides and their clears to the state-data ids
/// (`RemoteComposeState.overrideFloat` and `clearFloatOverride`, RemoteComposeState.java:314 and
/// :492 at androidx-main 66ea9cc4); a value this player carries into a new session is not an
/// override, so the bound does not apply to it. Kotlin twin: `RcStateDataBoundTest`.
@Suite struct NativeSwiftStateDataBoundTests {
  typealias Kind = NativeSwiftNamedVariableType

  /// The first id past the bound, where a host's override is dropped.
  static let firstIDPastTheBound = NativeSwiftStateData.maxStateData
  /// A value a session wrote, as a document action would, and carried into a new one.
  static let carriedFloat: Float = 7
  static let carriedInteger = 7
  static let carriedText = "carried"
  /// Any colour a host sets, opaque green.
  static let hostColor: UInt32 = 0xFF00_FF00

  static func session(declaring type: Int) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: HostValueEdgeDocuments.namedOnly(id: firstIDPastTheBound, type: type))
  }

  @Test func aCarriedFloatPastTheBoundIsRestored() throws {
    let session = try Self.session(declaring: Kind.float)

    let restored = session.restoreNamedValue(
      .float(Self.carriedFloat), forDeclaredName: HostValueEdgeFixtures.floatName)

    #expect(restored)
    #expect(
      try session.probeValues(timeSeconds: 0).floats[Self.firstIDPastTheBound] == Self.carriedFloat)
  }

  @Test func aCarriedTextPastTheBoundIsRestored() throws {
    let session = try Self.session(declaring: Kind.string)

    let restored = session.restoreNamedValue(
      .text(Self.carriedText), forDeclaredName: HostValueEdgeFixtures.floatName)

    #expect(restored)
    #expect(
      try session.probeValues(timeSeconds: 0).texts[Self.firstIDPastTheBound] == Self.carriedText)
  }

  /// `clearFloatOverride` returns before it touches an id past the bound.
  @Test func clearingAFloatPastTheBoundLeavesItsValue() throws {
    let session = try Self.session(declaring: Kind.float)
    session.restoreNamedValue(
      .float(Self.carriedFloat), forDeclaredName: HostValueEdgeFixtures.floatName)

    let cleared = session.clearNamedValue(HostValueEdgeFixtures.floatName)

    #expect(!cleared)
    #expect(
      try session.probeValues(timeSeconds: 0).floats[Self.firstIDPastTheBound] == Self.carriedFloat)
  }

  /// `clearIntegerOverride` returns before it touches an id past the bound.
  @Test func clearingAnIntegerPastTheBoundLeavesItsValue() throws {
    let session = try Self.session(declaring: Kind.int)
    session.restoreNamedValue(
      .integer(Self.carriedInteger), forDeclaredName: HostValueEdgeFixtures.floatName)

    let cleared = session.clearNamedValue(HostValueEdgeFixtures.floatName)

    #expect(!cleared)
    #expect(
      try session.probeValues(timeSeconds: 0).integers[Self.firstIDPastTheBound]
        == Self.carriedInteger)
  }

  /// `clearDataOverride` returns before it touches an id past the bound.
  @Test func clearingATextPastTheBoundLeavesItsValue() throws {
    let session = try Self.session(declaring: Kind.string)
    session.restoreNamedValue(
      .text(Self.carriedText), forDeclaredName: HostValueEdgeFixtures.floatName)

    let cleared = session.clearNamedValue(HostValueEdgeFixtures.floatName)

    #expect(!cleared)
    #expect(
      try session.probeValues(timeSeconds: 0).texts[Self.firstIDPastTheBound] == Self.carriedText)
  }

  /// `clearColorOverride` has no bound: a colour past it is still the host's to clear.
  @Test func clearingAColourPastTheBoundStillClearsIt() throws {
    let session = try Self.session(declaring: Kind.color)
    #expect(session.setColor(Self.hostColor, for: HostValueEdgeFixtures.floatName))

    let cleared = session.clearNamedValue(HostValueEdgeFixtures.floatName)

    #expect(cleared)
    #expect(try session.probeValues(timeSeconds: 0).colors[Self.firstIDPastTheBound] == nil)
  }
}
