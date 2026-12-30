import Foundation
import Testing

@testable import RcNativePlayerUIKit

/// Every component keeps one node, so its size is memory a document pays for each of them.
@Suite struct NativeLayoutNodeSizeTests {
  @Test func aNodeKeepsItsFlagsInTheGapsOfItsOptionalNumbers() {
    let bytesWithTheFlagsInTheGaps = 281

    #expect(MemoryLayout<NativeLayoutNode>.size == bytesWithTheFlagsInTheGaps)
  }

  #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @Test func theMacKeepsANodeAndItsSizesInABlockOf320Bytes() {
      let blockOfOneNodeAndItsSizes = 320

      let block = malloc_good_size(class_getInstanceSize(NativeMacLayoutPart.self))

      #expect(block == blockOfOneNodeAndItsSizes)
    }
  #endif
}
