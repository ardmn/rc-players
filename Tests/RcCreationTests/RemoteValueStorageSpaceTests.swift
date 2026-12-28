import Testing

@testable import RcCreation

/// A view tree holds and copies many lengths, so a number stays as small as one reference.
@Suite struct RemoteValueStorageSpaceTests {
  // A pointer of 32 bits has no bit left to tell a constant from a reference.
  #if _pointerBitWidth(_64)
    @Test func aNumberIsAsSmallAsOneReference() {
      #expect(MemoryLayout<RemoteFloat>.size <= MemoryLayout<UnsafeRawPointer>.size)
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
