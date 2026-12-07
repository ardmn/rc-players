import Foundation
import Testing

@testable import RcNativePlayerUIKit

/// The containers a frame marks for layout because they placed a moving item.
@MainActor @Suite struct NativeLayoutAnimationsContainersTests {
  private static let containerID = 1

  @Test func markingMarksEachAddedContainerForLayout() {
    let container = Self.container()
    var containers = NativeLayoutAnimations.ContainersOfMovingItems()
    containers.insert(container)

    containers.markForLayout()

    #expect(container.needsLayout)
  }

  @Test func aMarkedContainerIsNotMarkedAgainUntilAddedAgain() {
    let container = Self.container()
    var containers = NativeLayoutAnimations.ContainersOfMovingItems()
    containers.insert(container)
    containers.markForLayout()
    container.layOutTree(engine: NativeLayoutEngine())

    containers.markForLayout()

    #expect(!container.needsLayout)
  }

  @Test func aReleasedContainerIsNotKeptAlive() {
    var containers = NativeLayoutAnimations.ContainersOfMovingItems()
    weak var released: NativeSizeAnimationLayoutItem?
    do {
      let container = Self.container()
      released = container
      containers.insert(container)
    }

    #expect(released == nil)
    containers.markForLayout()
  }

  private static func container() -> NativeSizeAnimationLayoutItem {
    NativeSizeAnimationLayoutItem(node: NativeLayoutNode(kind: .box, componentID: containerID))
  }
}
