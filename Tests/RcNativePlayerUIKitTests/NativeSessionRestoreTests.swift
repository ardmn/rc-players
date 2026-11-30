import RcNativePlayerTestDocuments
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// `restoreNamedValues`, which a reopened native session starts from: it restores what fits and
/// names what does not.
@Suite struct NativeSessionRestoreTests {
  private static let floatName = "USER:level"
  private static let undeclaredName = "undeclared"
  /// Any id: the document declares nothing else.
  private static let floatID = 51

  /// A session over a document declaring one float, `floatName`.
  private static func openDocument() throws -> NativeSwiftDocumentSession {
    // Any distinct ids and size: the test reads only the named float.
    let (rootID, documentSide) = (1, 10)
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.u8(NativeSwiftWireOpcode.dataFloat).int(Self.floatID).float(0)
    wire.named(Self.floatID, NativeTestWire.NamedType.float, floatName)
    wire.u8(NativeSwiftWireOpcode.layoutRoot).int(rootID).u8(NativeSwiftWireOpcode.containerEnd)
    return NativeSwiftDocumentSession.open(
      prepared: try NativeSwiftPreparedDocument.decode(data: wire.data))
  }

  @Test func restoreNamedValuesNamesEachValueItCannotRestore() throws {
    let session = try Self.openDocument()

    let refusedNames = session.restoreNamedValues([
      (name: Self.undeclaredName, value: .float(1)),
      (name: Self.floatName, value: .float(2)),
      (name: Self.floatName, value: .float(.nan)),
    ])

    #expect(refusedNames == [Self.undeclaredName, Self.floatName])
    #expect(try session.probeValues(timeSeconds: 0).floats[Self.floatID] == 2)
  }
}
