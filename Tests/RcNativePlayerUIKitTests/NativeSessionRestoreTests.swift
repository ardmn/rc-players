import RcNativePlayerTestDocuments
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// `restoreNamedValues`, which a reopened native session starts from: it restores what fits and
/// names what does not.
@Suite struct NativeSessionRestoreTests {
  private static let floatName = "USER:level"
  private static let undeclaredName = "undeclared"
  /// Any ids and size: the test reads only the named float.
  private static let floatID = 51
  private static let rootID = 1
  private static let documentSide = 10

  /// A session over a document declaring one float, `floatName`.
  private static func openDocument() throws -> NativeSwiftDocumentSession {
    let wire = NativeTestWire()
    wire.header(width: Self.documentSide, height: Self.documentSide)
    wire.u8(NativeSwiftWireOpcode.dataFloat).int(Self.floatID).float(0)
    wire.named(Self.floatID, NativeTestWire.NamedType.float, floatName)
    wire.u8(NativeSwiftWireOpcode.layoutRoot).int(Self.rootID)
    wire.u8(NativeSwiftWireOpcode.containerEnd)
    return NativeSwiftDocumentSession.open(
      prepared: try NativeSwiftPreparedDocument.decode(data: wire.data))
  }

  @Test func restoreNamedValuesNamesEachValueItCannotRestore() throws {
    let session = try Self.openDocument()

    let refusedNames = session.restoreNamedValues([
      (name: Self.undeclaredName, value: .float(1)),
      (name: Self.floatName, value: .float(2)),
      // A float variable takes any float, NaN included, as AndroidX does; a text it cannot hold.
      (name: Self.floatName, value: .text("2")),
    ])

    #expect(refusedNames == [Self.undeclaredName, Self.floatName])
    #expect(try session.probeValues(timeSeconds: 0).floats[Self.floatID] == 2)
  }
}
