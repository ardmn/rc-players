import Foundation
import Testing

@testable import RcNativePlayerCore

/// A snapshot resolves the component tree recursively, one `resolve` per level, and must fit the
/// stack a secondary thread has on Apple platforms: 512 KiB, the size of Swift concurrency's
/// threads, where Swift Testing runs every test and where a host may well take a snapshot. When
/// `resolve` built each node's snapshot inline, its debug-build frame was over 16 KiB, and the
/// deepest Apple UI test trees (`RemoteAppleUITests.disabledControlsTakeNoTaps`) overflowed that
/// stack on macOS (#1233).
///
/// The test resolves a deep tree on a thread of exactly that size, on every platform, so the Linux
/// job catches a regression too (its own threads are 8 MiB). An overflow crashes the test process:
/// that crash is the failure.
struct NativeSwiftDeepTreeSnapshotTests {
  private typealias Op = NativeSwiftWireOpcode

  /// The stack a secondary thread gets on Apple platforms.
  private static let secondaryThreadStackBytes = 512 << 10

  /// Nested boxes; each is a box and its content node, so two levels of the tree.
  private static let boxCount = 20

  /// The id of the outermost box; box `index` has id `firstBoxID + index`.
  private static let firstBoxID = 10

  /// How long the resolving thread may take before the test fails rather than waits on.
  private static let timeout: DispatchTimeInterval = .seconds(60)

  /// A root holding `boxCount` padded boxes, each inside the last.
  private static func deeplyNestedDocument() -> Data {
    let writer = Writer()
    writer.header(width: 400, height: 400)
    writer.u8(Op.layoutRoot).int(1)
    for index in 0..<boxCount {
      writer.u8(Op.layoutBox).int(firstBoxID + index).int(-1).int(1).int(1)
      writer.u8(Op.modifierPadding).float(1).float(1).float(1).float(1)
      writer.u8(Op.layoutContent).int(-1)
    }
    for _ in 0..<boxCount {
      writer.u8(Op.containerEnd).u8(Op.containerEnd)
    }
    writer.u8(Op.containerEnd)
    return writer.data
  }

  /// The tree's depth and its innermost box's kind, walked without recursion.
  private static func depthAndInnermostKind(
    of root: NativeSwiftNodeSnapshot
  ) -> (depth: Int, innermostKind: NativeSwiftNodeSnapshot.Kind?) {
    let innermostID = firstBoxID + boxCount - 1
    var deepest = 0
    var innermostKind: NativeSwiftNodeSnapshot.Kind?
    var pending = [(root, 1)]
    while let (node, depth) = pending.popLast() {
      deepest = max(deepest, depth)
      if node.componentID == innermostID { innermostKind = node.kind }
      pending.append(contentsOf: node.children.map { ($0, depth + 1) })
    }
    return (deepest, innermostKind)
  }

  @Test func aDeepTreeResolvesOnASecondaryThreadsStack() throws {
    let data = Self.deeplyNestedDocument()
    final class Outcome: @unchecked Sendable {
      var root: NativeSwiftNodeSnapshot?
      var error: (any Error)?
      let done = DispatchSemaphore(value: 0)
    }
    let outcome = Outcome()
    let thread = Thread {
      do {
        outcome.root = try NativeSwiftDocumentSession.open(data: data).snapshot().root
      } catch {
        outcome.error = error
      }
      outcome.done.signal()
    }
    thread.stackSize = Self.secondaryThreadStackBytes
    thread.start()
    // Timed, so a thread that never finishes fails the test instead of hanging the run.
    let finished = outcome.done.wait(timeout: .now() + Self.timeout) == .success
    try #require(finished, "the snapshot did not finish within \(Self.timeout)")
    #expect(outcome.error == nil, "\(String(describing: outcome.error))")

    let root = try #require(outcome.root)
    let (depth, innermostKind) = Self.depthAndInnermostKind(of: root)
    #expect(innermostKind == .box)
    #expect(depth >= 2 * Self.boxCount)
  }
}
