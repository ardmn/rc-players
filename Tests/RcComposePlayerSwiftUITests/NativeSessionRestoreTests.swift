import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// `restoreNamedValues`, which a reopened native session starts from: it restores what fits and
/// names what does not, which the differential's reopen fails on.
@MainActor
@Suite struct NativeSessionRestoreTests {
  @Test func restoreNamedValuesNamesEachValueItCannotRestore() throws {
    let fixture = try DifferentialFixture.load()
    let session = NativeSwiftDocumentSession.open(
      prepared: try NativeSwiftPreparedDocument.decode(data: fixture.document))
    let floatName = try #require(fixture.variables.first { $0.type == .float }?.name)
    let undeclaredName = "undeclared"

    let refusedNames = session.restoreNamedValues([
      (name: undeclaredName, value: .float(1)),
      (name: floatName, value: .float(2)),
      (name: floatName, value: .float(.nan)),
    ])

    #expect(refusedNames == [undeclaredName, floatName])
  }
}
