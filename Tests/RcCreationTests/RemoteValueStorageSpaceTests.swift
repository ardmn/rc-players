import Testing

@testable import RcCreation

/// A view tree holds and copies many lengths, so a number stays as small as one reference.
@Suite struct RemoteValueStorageSpaceTests {
  @Test func aNumberIsAsSmallAsOneReference() {
    #expect(MemoryLayout<RemoteFloat>.size <= MemoryLayout<UnsafeRawPointer>.size)
  }

  #if RemoteState
    /// A constant behind a reference would be allocated for each literal; any other node in place
    /// would make every number larger.
    @Test func onlyAConstantNumberIsHeldInPlace() {
      let casesInPlace = RemoteTypeLayout.casePayloads(of: RemoteFloat.Node.self)
        .filter { !$0.isIndirect }

      #expect(
        casesInPlace.map { ObjectIdentifier($0.payload) } == [ObjectIdentifier(BitExactFloat.self)])
    }
  #endif
}
