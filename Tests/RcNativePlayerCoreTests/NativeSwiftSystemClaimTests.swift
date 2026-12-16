import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Kotlin's `rcClaimedSystemIdsOf`: a system id the document declares a value at is the
/// document's, so the player never loads its own value there, not even when the session opens.
@Suite struct NativeSwiftSystemClaimTests {
  private typealias Op = NativeSwiftWireOpcode
  private static let claimedSystemID = NativeSwiftSystemVariables.density
  private static let referencedID = 50
  private static let referencedValue: Float = 7
  private static let boundComponentID = 5
  private static let documentSide = 100
  private static let rootComponentID = 1

  private static func openedValues(declaring declare: (Writer) -> Void) throws -> [Int: Float] {
    let document = Writer()
    document.header(width: documentSide, height: documentSide)
    declare(document)
    document.u8(Op.layoutRoot).int(rootComponentID).u8(Op.containerEnd)
    return try NativeSwiftDocumentSession.open(data: document.data).currentValues().floats
  }

  @Test func anUndeclaredSystemIDHoldsThePlayersValueWhenTheSessionOpens() throws {
    let floats = try Self.openedValues { _ in }

    #expect(floats[Self.claimedSystemID] == 1, "the default host density")
  }

  /// A component value nothing measured yet reads 0, which the density must not replace.
  @Test func aComponentValueClaimsItsSystemID() throws {
    let floats = try Self.openedValues {
      $0.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
        .int(Self.boundComponentID).int(Self.claimedSystemID)
    }

    #expect(floats[Self.claimedSystemID] == 0)
  }

  /// A `FloatConstant` that names another value claims its id, though it runs as an expression.
  @Test func aFloatConstantNamingAnotherValueClaimsItsSystemID() throws {
    let floats = try Self.openedValues {
      $0.u8(Op.dataFloat).int(Self.referencedID).float(Self.referencedValue)
      $0.u8(Op.dataFloat).int(Self.claimedSystemID).int(Writer.nanReference(Self.referencedID))
    }

    #expect(floats[Self.claimedSystemID] == Self.referencedValue, "written on open, as AndroidX")
  }
}
