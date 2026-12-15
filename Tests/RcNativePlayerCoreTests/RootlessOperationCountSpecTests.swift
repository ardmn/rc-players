import Testing

@testable @_spi(RemoteComposeController) @_spi(Conformance) import RcNativePlayerCore

/// Conformance `ops:count` is what AndroidX's `CoreDocument.initFromBuffer` keeps: the Header plus
/// every top-level operation (`nestContainers`, CoreDocument.java:1346), with no implicit root.
/// Spec: <https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/CoreDocument.java#1296>.
@Suite struct RootlessOperationCountSpecTests {
  /// An AndroidX-written fixture and the `CoreDocument.getOperations().size()` AndroidX printed
  /// (`Fixtures/rootless-operation-counts-androidx.java.txt`).
  struct AndroidXCount: CustomTestStringConvertible, Sendable {
    let fixture: String
    let operations: Int

    var testDescription: String { "\(fixture) -> \(operations)" }
  }

  /// Rootless documents: N = 0...3 empty top-level layouts, boxes only, an input last, an input
  /// first, inputs only, and an input on both sides of a box.
  static let flatRootless = [
    AndroidXCount(fixture: "rootless-0.rc", operations: 1),
    AndroidXCount(fixture: "rootless-1-boxes.rc", operations: 2),
    AndroidXCount(fixture: "rootless-1-with-input.rc", operations: 2),
    AndroidXCount(fixture: "rootless-2-boxes.rc", operations: 3),
    AndroidXCount(fixture: "rootless-2-with-input.rc", operations: 3),
    AndroidXCount(fixture: "rootless-2-input-first.rc", operations: 3),
    AndroidXCount(fixture: "rootless-2-inputs.rc", operations: 3),
    AndroidXCount(fixture: "rootless-3-boxes.rc", operations: 4),
    AndroidXCount(fixture: "rootless-3-with-input.rc", operations: 4),
    AndroidXCount(fixture: "rootless-3-mixed.rc", operations: 4),
  ]

  /// A top-level box whose content holds a box and an input, then a top-level input: the nested
  /// layouts stay inside the box, so AndroidX counts Header + 2.
  static let nestedRootless = AndroidXCount(fixture: "rootless-2-nested.rc", operations: 3)

  /// A draw command, which opens the implicit canvas, then two boxes: the boxes stay top level in
  /// AndroidX's list, so it counts Header + DrawRect + 2.
  static let canvasThenBoxes = AndroidXCount(fixture: "rootless-canvas-2-boxes.rc", operations: 4)

  /// A top-level box with the document's own component id 0: first or second of two boxes, or
  /// after a draw command (Header + DrawRect + box).
  static let zeroIDLayouts = [
    AndroidXCount(fixture: "rootless-zero-id-first.rc", operations: 3),
    AndroidXCount(fixture: "rootless-zero-id-second.rc", operations: 3),
    AndroidXCount(fixture: "rootless-canvas-zero-id.rc", operations: 3),
  ]

  /// One document per top-level operation kind. AndroidX counts the list `expandMacros` returns
  /// (CoreDocument.java:1348): containers (conditional, loop, ReferencedOperations, a box) are one
  /// operation each, while pattern calls, for-each and IncludeReferencedOperations are replaced by
  /// the operations they expand into.
  static let topLevelKinds = [
    AndroidXCount(fixture: "rootless-foreach-2-boxes.rc", operations: 4),
    AndroidXCount(fixture: "rootless-pattern-2-boxes.rc", operations: 3),
    AndroidXCount(fixture: "toplevel-conditional-box.rc", operations: 2),
    AndroidXCount(fixture: "toplevel-loop-draw.rc", operations: 2),
    AndroidXCount(fixture: "toplevel-include-referenced-box.rc", operations: 3),
    AndroidXCount(fixture: "toplevel-foreach-2-items-draw.rc", operations: 4),
    AndroidXCount(fixture: "toplevel-pattern-block-argument-box.rc", operations: 2),
    AndroidXCount(fixture: "toplevel-nested-pattern-box.rc", operations: 2),
    AndroidXCount(fixture: "toplevel-box-holding-pattern.rc", operations: 2),
    AndroidXCount(fixture: "toplevel-conditional-holding-pattern.rc", operations: 2),
  ]

  /// Control: a RootLayout holding a box and an input is Header + RootLayoutComponent.
  static let rooted = AndroidXCount(fixture: "rooted-box-and-input.rc", operations: 2)

  private static func linkedOperationCount(_ fixture: String) throws -> Int {
    try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data(fixture), toleratingRootlessData: true
    ).linkedOperationCount
  }

  @Test(arguments: flatRootless)
  func eachTopLevelLayoutOfARootlessDocumentIsOneOperation(_ expected: AndroidXCount) throws {
    let count = try Self.linkedOperationCount(expected.fixture)

    #expect(count == expected.operations)
  }

  @Test func layoutsNestedUnderATopLevelLayoutAreNotCounted() throws {
    let count = try Self.linkedOperationCount(Self.nestedRootless.fixture)

    #expect(count == Self.nestedRootless.operations)
  }

  @Test func layoutsAfterTheImplicitCanvasAreTopLevelOperations() throws {
    let count = try Self.linkedOperationCount(Self.canvasThenBoxes.fixture)

    #expect(count == Self.canvasThenBoxes.operations)
  }

  @Test(arguments: zeroIDLayouts)
  func aTopLevelLayoutMayUseComponentIDZero(_ expected: AndroidXCount) throws {
    let count = try Self.linkedOperationCount(expected.fixture)

    #expect(count == expected.operations)
  }

  @Test(arguments: topLevelKinds)
  func eachOperationOfTheExpandedTopLevelListCountsOnce(_ expected: AndroidXCount) throws {
    let count = try Self.linkedOperationCount(expected.fixture)

    #expect(count == expected.operations)
  }

  /// AndroidX keeps the three boxes as siblings in its top-level list, so the tree the probes read
  /// holds them side by side under the one root, not each under a root of its own.
  @Test func topLevelLayoutsOfARootlessDocumentAreSiblings() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("rootless-3-boxes.rc"), toleratingRootlessData: true)

    let root = try session.snapshot(timeSeconds: 0).root

    #expect(root.children.map(\.componentKind) == ["BoxLayout", "BoxLayout", "BoxLayout"])
  }

  /// A strict open (playback) still refuses a rootless document with layouts, one or several.
  /// AndroidX's View player plays them; that playback change is tracked separately and flips this.
  @Test(arguments: [
    ("rootless-1-boxes.rc", "Missing root component"),
    ("rootless-2-boxes.rc", "more than one root component"),
  ])
  func aStrictOpenStillRefusesARootlessLayout(fixture: String, refusal: String) throws {
    let reason = try Self.strictRefusal(of: fixture)

    #expect(reason?.contains(refusal) == true)
  }

  /// Why a strict open refuses `fixture`, or nil when it opens.
  private static func strictRefusal(of fixture: String) throws -> String? {
    let document = try NativeTestFixtures.data(fixture)
    do {
      _ = try NativeSwiftDocumentSession.open(data: document)
      return nil
    } catch {
      return String(describing: error)
    }
  }

  /// Strict spans refuse top-level layouts with no RootLayout, but a draw command first opens the
  /// implicit canvas they then belong to, a document AndroidX keeps and plays (Header, DrawRect,
  /// BoxLayout, BoxLayout).
  @Test func strictSpansAcceptLayoutsOnlyAfterTheImplicitCanvas() throws {
    let canvasSpans = try NativeSwiftDocumentSession.operationSpans(
      in: NativeTestFixtures.data(Self.canvasThenBoxes.fixture))
    let rootlessRefused = (try? NativeSwiftDocumentSession.operationSpans(
      in: NativeTestFixtures.data("rootless-2-boxes.rc"))) == nil

    #expect(!canvasSpans.isEmpty)
    #expect(rootlessRefused)
  }

  @Test func aRootedDocumentCountsItsRootAsOneOperation() throws {
    let count = try Self.linkedOperationCount(Self.rooted.fixture)

    #expect(count == Self.rooted.operations)
  }

  /// AndroidX's `nestContainers` never keeps a ContainerEnd (CoreDocument.java:1486-1513), so the
  /// terminator after the root is not an operation.
  @Test func aDocumentLevelContainerEndIsNotCounted() throws {
    var terminated = try NativeTestFixtures.data(Self.rooted.fixture)
    terminated.append(UInt8(NativeSwiftWireOpcode.containerEnd))

    let count = try NativeSwiftDocumentSession.open(data: terminated, toleratingRootlessData: true)
      .linkedOperationCount

    #expect(count == Self.rooted.operations)
  }
}
