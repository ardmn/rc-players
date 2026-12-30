import Testing

@testable import RcNativePlayerUIKit

/// Every component keeps one node, so its size is memory a document pays for each of them.
@Suite struct NativeLayoutNodeSizeTests {
  @Test func aNodeKeepsItsFlagsInTheGapsOfItsOptionalNumbers() {
    let bytesWithTheFlagsInTheGaps = 281

    #expect(MemoryLayout<NativeLayoutNode>.size == bytesWithTheFlagsInTheGaps)
  }
}
