import Testing

@testable import RcCreation

/// A view tree and its environment hold and copy many lengths and colours, so both stay small.
@Suite struct RemoteValueStorageSpaceTests {
  /// Every case but the constant one is behind a reference.
  @Test func aNumberIsAsSmallAsOneReference() {
    #expect(MemoryLayout<RemoteFloat>.size <= MemoryLayout<UnsafeRawPointer>.size)
  }

  @Test func aColourIsOneReference() {
    #expect(MemoryLayout<RemoteColor>.size == MemoryLayout<UnsafeRawPointer>.size)
  }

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
