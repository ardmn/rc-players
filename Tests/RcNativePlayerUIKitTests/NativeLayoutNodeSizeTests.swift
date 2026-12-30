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
      let part = NativeMacLayoutPart(layoutNode: NativeLayoutNode(kind: .box))
      let blockOfOneNodeAndItsSizes = 320

      #expect(malloc_size(Unmanaged.passUnretained(part).toOpaque()) == blockOfOneNodeAndItsSizes)
    }
  #endif
}
