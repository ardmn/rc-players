import Testing

@testable import RcCreation

/// A view tree holds and copies many lengths, so a number stays as small as one reference.
@Suite struct RemoteValueStorageSpaceTests {
  // A constant fills all 32 bits of a smaller word and leaves none to tell it from a reference.
  #if _pointerBitWidth(_64)
    @Test func aNumberIsAsSmallAsOneReference() {
      #expect(MemoryLayout<RemoteFloat>.size <= MemoryLayout<UnsafeRawPointer>.size)
    }

    /// The bytes a command took while every number was a reference: at 42165ccb4.
    private static let commandStrideWithReferences = 128

    /// A canvas records thousands of commands.
    @Test func aCanvasCommandIsAsSmallAsWithReferencesOnly() {
      #expect(
        MemoryLayout<RemoteGraphicsContext.Command>.stride <= Self.commandStrideWithReferences)
    }
  #endif

  #if RemoteState
    /// A constant behind a reference would be allocated for each literal.
    @Test func onlyAConstantNumberIsHeldInPlace() {
      let casesInPlace = RemoteTypeLayout.casePayloads(of: RemoteFloat.Node.self)
        .filter { !$0.isIndirect }

      #expect(
        casesInPlace.map { ObjectIdentifier($0.payload) } == [ObjectIdentifier(BitExactFloat.self)])
    }
  #endif
}
