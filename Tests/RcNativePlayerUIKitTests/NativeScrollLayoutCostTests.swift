import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// What a scroll extent costs the UIKit player's engine, in whole-document resolves and session
/// copies (`NativeSessionWorkCount`): a scroll layout the view hands over costs a resolve only when
/// it changes something the view could not show, and a frame's session is copied only for a
/// refinement.
@Suite struct NativeScrollLayoutCostTests {
  /// A layout the session already holds changes nothing, so it resolves nothing, shown or not.
  @Test func anUnchangedScrollLayoutResolvesNothing() async throws {
    let (engine, pager) = try await openPaged()
    let layout = pagedLayout(pager, hostDimension: 480)
    #expect(try await engine.apply(.scrollLayouts([handOff(layout, isShown: true)])).accepted)
    let resolvesBefore = engine.workCount.resolves

    for isShown in [true, false] {
      let update = try await engine.apply(.scrollLayouts([handOff(layout, isShown: isShown)]))
      #expect(!update.accepted)
      #expect(update.frame == nil)
    }
    #expect(engine.workCount.resolves == resolvesBefore)
  }

  /// A changed layout the view already shows is loaded without a resolve, and the next frame reads
  /// it and carries it as the layout its session held.
  @Test func aShownScrollLayoutIsLoadedWithoutAResolve() async throws {
    let (engine, pager) = try await openPaged()
    let layout = pagedLayout(pager, hostDimension: 480)
    let resolvesBefore = engine.workCount.resolves

    let update = try await engine.apply(.scrollLayouts([handOff(layout, isShown: true)]))
    #expect(update.accepted)
    #expect(update.frame == nil)
    #expect(engine.workCount.resolves == resolvesBefore)

    let next = try await engine.frame(at: 0, wallClock: nil)
    #expect(firstScroll(in: next.snapshot.root)?.scrollMaximum == layout[pager]?.maximumOffset)
    #expect(next.heldScrollLayout == layout)
  }

  /// Consecutive layouts queue as one input, which loads them in order and resolves once.
  @Test func consecutiveScrollLayoutsCoalesceIntoOneResolve() async throws {
    let (engine, pager) = try await openPaged()
    let widths: [Float] = [480, 560, 640]
    var queue = NativeBoundedQueue<NativePlayerEngine.Input>(capacity: 2)
    func enqueue(_ input: NativePlayerEngine.Input) -> Bool {
      queue.append(input) { $0.coalescing($1) }
    }
    for width in widths {
      let took = enqueue(
        .scrollLayouts([handOff(pagedLayout(pager, hostDimension: width), isShown: false)]))
      #expect(took)
    }
    // Other input breaks the run: the layout after it is not merged across it, and finds the
    // queue full.
    let tookTheClick = enqueue(.clickAreas(x: 0, y: 0))
    let tookTheLayoutAfterIt = enqueue(.scrollLayouts([]))
    #expect(tookTheClick)
    #expect(!tookTheLayoutAfterIt)
    #expect(queue.count == 2)
    let first = queue.popFirst()
    let coalesced = try #require(first)
    guard case .scrollLayouts(let handOffs) = coalesced else {
      Issue.record("expected the scroll layouts first, got \(coalesced)")
      return
    }
    #expect(handOffs.map { $0.measurements[pager]?.hostDimension } == widths)
    let resolvesBefore = engine.workCount.resolves

    let update = try await engine.apply(coalesced)
    #expect(engine.workCount.resolves - resolvesBefore == 1)
    let last = pagedLayout(pager, hostDimension: 640)
    #expect(
      firstScroll(in: try #require(update.frame).snapshot.root)?.scrollMaximum
        == last[pager]?.maximumOffset)
  }

  /// A frame its view laid out without refining is not copied when the session moves on; one the
  /// view has not settled is copied then, once, and its refinement runs on that copy.
  @Test func aFrameIsCopiedOnlyForARefinement() async throws {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let openedCopy = try #require(opened.sessionCopy)
    openedCopy.waive()

    let unsettled = try await engine.frame(at: 0, wallClock: nil)
    #expect(engine.workCount.copies == 0)
    _ = try await engine.frame(at: 0, wallClock: nil)
    #expect(engine.workCount.copies == 1)

    let resolvesBefore = engine.workCount.resolves
    let copy = try #require(unsettled.sessionCopy)
    for _ in 0..<2 {
      #expect(
        try copy.refinedSnapshot(timeSeconds: 0, wallClock: nil, measuredComponents: [:]) != nil)
    }
    #expect(engine.workCount.copies == 1)
    #expect(engine.workCount.resolves - resolvesBefore == 2)
    // The waived first frame's session has changed since, so it has nothing left to refine on.
    #expect(
      try openedCopy.refinedSnapshot(timeSeconds: 0, wallClock: nil, measuredComponents: [:])
        == nil)
  }

  /// A waived frame refined while the session is unchanged is copied then, from the live session.
  @Test func aWaivedFrameIsCopiedWhenItIsRefinedBeforeTheSessionChanges() async throws {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let copy = try #require(opened.sessionCopy)
    copy.waive()

    #expect(try copy.refinedSnapshot(timeSeconds: 0, wallClock: nil, measuredComponents: [:]) != nil)
    #expect(engine.workCount.copies == 1)
    _ = try await engine.frame(at: 0, wallClock: nil)
    #expect(engine.workCount.copies == 1)
  }

  private func openPaged() async throws -> (NativePlayerEngine, pager: Int) {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    return (engine, try #require(firstScroll(in: opened.snapshot.root)).componentID)
  }

  /// The paged fixture's four 480-pixel pages in a pager `hostDimension` pixels wide.
  private func pagedLayout(_ pager: Int, hostDimension: Float)
    -> [Int: NativeSwiftScrollMeasurement]
  {
    [
      pager: NativeSwiftScrollMeasurement(
        hostDimension: hostDimension, contentDimension: 1920, maxScrollPosition: 1440)
    ]
  }

  private func handOff(_ layout: [Int: NativeSwiftScrollMeasurement], isShown: Bool)
    -> NativeScrollLayoutHandOff
  {
    NativeScrollLayoutHandOff(measurements: layout, isShown: isShown)
  }
}
