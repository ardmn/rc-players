import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// What a scroll extent costs the UIKit engine in resolves and session copies
/// (`NativeSessionWorkCount`).
@Suite struct NativeScrollLayoutCostTests {
  /// A layout the session already holds and the view shows changes nothing, so it costs nothing.
  @Test func anUnchangedShownScrollLayoutResolvesNothing() async throws {
    let (engine, pager) = try await openPaged()
    let layout = try pagedLayout(pager, viewportPages: 1)
    _ = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))
    let before = engine.workCount.resolves

    let update = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))

    #expect(!update.accepted)
    #expect(update.frame == nil)
    #expect(engine.workCount.resolves == before)
  }

  /// A layout the session already holds leaves the session untouched, so the latest frame is not
  /// copied for it.
  @Test func anUnchangedShownScrollLayoutCopiesNothing() async throws {
    let (engine, pager) = try await openPaged()
    let layout = try pagedLayout(pager, viewportPages: 1)
    let shownLayout = handOff(layout, isShown: true)
    _ = try await engine.apply(.scrollLayout(shownLayout))
    let copiesBefore = engine.workCount.copies

    _ = try await engine.apply(.scrollLayout(shownLayout))

    #expect(engine.workCount.copies == copiesBefore)
  }

  /// The frame before a write gets the one copy of the session; the undo of the write needs none.
  @Test func aWriteOfANamedFloatCopiesTheSessionOnce() async throws {
    let maximumName = "scrollMaximum"
    let (engine, _) = try await NativePlayerEngine.open(
      data: NativeTestDocuments.scrolledRow(maximumName: maximumName),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let copiesBefore = engine.workCount.copies

    let maximums: [Float] = [1, 2]
    for maximum in maximums {
      let written = try await engine.apply(.setNamed(maximumName, value: .float(maximum)))
      try #require(written.accepted)
    }

    #expect(engine.workCount.copies == copiesBefore + maximums.count)
  }

  /// The frame of a refused write is never shown, so only the frame before it needs a copy.
  @Test func aRefusedWriteThatIsTakenBackCopiesTheSessionOnce() async throws {
    let maximumName = "scrollMaximum"
    let (engine, _) = try await NativePlayerEngine.open(
      data: NativeTestDocuments.scrolledRow(maximumName: maximumName),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let copiesBefore = engine.workCount.copies
    _ = try await engine.apply(.setNamed(maximumName, value: .float(1)))

    #expect(await engine.undoNamedWrite())

    #expect(engine.workCount.copies == copiesBefore + 1)
  }

  /// A layout the view could not show gets a frame even when the session already holds it.
  @Test func anUnshownScrollLayoutGetsAFrame() async throws {
    let (engine, pager) = try await openPaged()
    let layout = try pagedLayout(pager, viewportPages: 1)
    _ = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))
    let before = engine.workCount.resolves

    let update = try await engine.apply(.scrollLayout(handOff(layout, isShown: false)))

    #expect(update.frame != nil)
    #expect(engine.workCount.resolves - before == 1)
  }

  /// A layout that changes the extents is resolved once, into a frame that reads them and carries
  /// the layout as the one its session held.
  @Test func aChangedScrollLayoutIsResolvedIntoOneFrame() async throws {
    let (engine, pager) = try await openPaged()
    let layout = try pagedLayout(pager, viewportPages: 1)
    let before = engine.workCount.resolves

    let update = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))

    let frame = try #require(update.frame)
    #expect(update.accepted)
    #expect(engine.workCount.resolves - before == 1)
    #expect(firstScroll(in: frame.snapshot.root)?.scrollMaximum == layout[pager]?.maximumOffset)
    #expect(frame.heldScrollLayout == layout)
  }

  /// Consecutive layouts queue as one input.
  @Test func consecutiveScrollLayoutsQueueAsOneInput() throws {
    var queue = NativeBoundedQueue<NativePlayerEngine.Input>(capacity: 1)
    let pager = 1

    for viewportPages: Float in [1, 1.5, 2] {
      let layout = try pagedLayout(pager, viewportPages: viewportPages)
      let took = queue.append(.scrollLayout(handOff(layout, isShown: true))) { $0.coalescing($1) }
      #expect(took)
    }

    #expect(queue.count == 1)
  }

  /// A merged layout keeps each scroll's latest measurement, and is shown only if both were.
  @Test func aMergedLayoutKeepsEachScrollsLatestMeasurement() throws {
    let first = 1
    let second = 2
    let bothAtOnePage = try pagedLayout(first, viewportPages: 1)
      .merging(try pagedLayout(second, viewportPages: 1)) { $1 }
    let earlier = handOff(bothAtOnePage, isShown: false)
    let later = handOff(try pagedLayout(second, viewportPages: 2), isShown: true)

    let merged = earlier.followed(by: later)

    #expect(merged.measurements[first] == earlier.measurements[first])
    #expect(merged.measurements[second] == later.measurements[second])
    #expect(!merged.isShown)
  }

  /// Other input breaks a run of layouts: a layout after it is not merged across it.
  @Test func scrollLayoutsDoNotMergeAcrossOtherInput() throws {
    var queue = NativeBoundedQueue<NativePlayerEngine.Input>(capacity: 2)
    let layout = handOff(try pagedLayout(1, viewportPages: 1), isShown: true)
    func enqueue(_ input: NativePlayerEngine.Input) -> Bool {
      queue.append(input) { $0.coalescing($1) }
    }

    let tookTheLayout = enqueue(.scrollLayout(layout))
    let tookTheClick = enqueue(.clickAreas(x: 0, y: 0))
    let tookTheLayoutAfterIt = enqueue(.scrollLayout(layout))

    #expect(tookTheLayout && tookTheClick)
    #expect(!tookTheLayoutAfterIt)
  }

  /// A host's write of an extent variable wins until it is cleared, and then the layout's value
  /// is back, without waiting for the layout to change.
  @Test func aClearedExtentVariableTakesTheLayoutsValueAgain() async throws {
    let maximumName = "scrollMaximum"
    let (engine, _) = try await NativePlayerEngine.open(
      data: NativeTestDocuments.scrolledRow(maximumName: maximumName),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let layout = try pagedLayout(NativeTestDocuments.scrolledRowID, viewportPages: 1)
    let layoutMaximum = try #require(layout[NativeTestDocuments.scrolledRowID]?.maximumOffset)
    let hostMaximum = layoutMaximum / 2
    _ = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))

    let written = try await engine.apply(.setNamed(maximumName, value: .float(hostMaximum)))
    let cleared = try await engine.apply(.clearNamed(maximumName))

    #expect(try scrollMaximum(in: written) == hostMaximum)
    #expect(try scrollMaximum(in: cleared) == layoutMaximum)
  }

  /// A document action's write of an extent variable overrides it, as AndroidX's action does, so
  /// the layout's value loads over it neither in the frame nor in a refinement of that frame: the
  /// frame needs no refinement to match it.
  @Test func anActionsWriteOfAnExtentVariableWinsInTheFrameAndItsRefinement() async throws {
    let layout = try pagedLayout(NativeTestDocuments.scrolledRowID, viewportPages: 1)
    let layoutMaximum = try #require(layout[NativeTestDocuments.scrolledRowID]?.maximumOffset)
    let actionMaximum = layoutMaximum / 2
    let (engine, _) = try await NativePlayerEngine.open(
      data: NativeTestDocuments.scrolledRow(
        maximumName: "scrollMaximum", tapWritesMaximum: actionMaximum),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    _ = try await engine.apply(.scrollLayout(handOff(layout, isShown: true)))

    let tapped = try await engine.click(componentID: NativeTestDocuments.scrolledRowID, at: 0)

    let frame = try #require(tapped.frame)
    let copy = try #require(frame.sessionCopy)
    let refined = try copy.refinedSnapshot(
      timeSeconds: 0, wallClock: nil,
      measuredComponents: layout.mapValues {
        NativeSwiftMeasuredSize(width: 0, height: 0, scroll: $0)
      })
    let frameMaximum = firstScroll(in: frame.snapshot.root)?.scrollMaximum
    let refinedMaximum = firstScroll(in: refined.root)?.scrollMaximum
    #expect(frameMaximum == actionMaximum)
    #expect(refinedMaximum == actionMaximum)
  }

  /// Merged layouts load every scroll's latest measurement, but the session holds only the last
  /// layout's: a scroll gone since is not held, so the view's next layout still matches.
  @Test func aMergedLayoutHoldsOnlyTheLastLayoutsMeasurements() async throws {
    let (engine, pager) = try await openPaged()
    let goneSince = pager + 1
    let bothScrolls = try pagedLayout(pager, viewportPages: 1)
      .merging(try pagedLayout(goneSince, viewportPages: 1)) { $1 }
    let pagerOnly = try pagedLayout(pager, viewportPages: 2)
    let merged = handOff(bothScrolls, isShown: true).followed(by: handOff(pagerOnly, isShown: true))

    let update = try await engine.apply(.scrollLayout(merged))

    #expect(try #require(update.frame).heldScrollLayout == pagerOnly)
  }

  /// A frame is copied once, just before the session next changes, and every refinement of it
  /// runs on that copy.
  @Test func aFrameIsCopiedOnceWhenTheSessionChanges() async throws {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    #expect(engine.workCount.copies == 0)

    _ = try await engine.frame(at: 0, wallClock: nil)
    let resolvesBefore = engine.workCount.resolves
    let copy = try #require(opened.sessionCopy)
    for _ in 0..<2 {
      _ = try copy.refinedSnapshot(timeSeconds: 0, wallClock: nil, measuredComponents: [:])
    }

    #expect(engine.workCount.copies == 1)
    #expect(engine.workCount.resolves - resolvesBefore == 2)
  }

  /// A frame refined while the session is unchanged is copied then, and not again when the session
  /// changes.
  @Test func aFrameRefinedBeforeTheSessionChangesIsCopiedThen() async throws {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let copy = try #require(opened.sessionCopy)

    _ = try copy.refinedSnapshot(timeSeconds: 0, wallClock: nil, measuredComponents: [:])
    #expect(engine.workCount.copies == 1)
    _ = try await engine.frame(at: 0, wallClock: nil)

    #expect(engine.workCount.copies == 1)
  }

  /// A document that binds a component's size is refined every frame, so the engine copies each
  /// frame's session at once, off the main actor.
  @Test func aSizeBoundDocumentsFrameIsCopiedByTheEngine() async throws {
    let (engine, _) = try await NativePlayerEngine.open(
      data: NativeTestFixtures.data("IndeterminateCircularProgress-400x400.rc"),
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    #expect(engine.workCount.copies == 1)

    _ = try await engine.frame(at: 0, wallClock: nil)

    #expect(engine.workCount.copies == 2)
  }

  /// A frame built outside the engine, which never tells it the session changed, copies at once.
  @Test func aFrameBuiltOutsideTheEngineIsCopiedAtOnce() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: ScrollMetricsDocument.paged.encodedBytes)
    let workCount = NativeSessionWorkCount()

    _ = NativePlayerEngine.Frame(
      session: session, snapshot: try session.snapshot(), wallClock: nil, workCount: workCount)

    #expect(workCount.copies == 1)
  }

  private func openPaged() async throws -> (NativePlayerEngine, pager: Int) {
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    return (engine, try #require(firstScroll(in: opened.snapshot.root)).componentID)
  }

  /// The paged fixture's pages, in pixels, in a pager `viewportPages` pages wide at `scroll`.
  private func pagedLayout(_ scroll: Int, viewportPages: Float) throws
    -> [Int: NativeSwiftScrollMeasurement]
  {
    let page = try ScrollMetricsDocument.pagePixels
    let pageCount = Float(ScrollMetricsDocument.pageCount)
    return [
      scroll: NativeSwiftScrollMeasurement(
        hostDimension: viewportPages * page, contentDimension: pageCount * page,
        maxScrollPosition: (pageCount - 1) * page)
    ]
  }

  private func handOff(_ layout: [Int: NativeSwiftScrollMeasurement], isShown: Bool)
    -> NativeScrollLayoutHandOff
  {
    NativeScrollLayoutHandOff(measurements: layout, isShown: isShown)
  }

  /// The maximum offset the first scroll in `update`'s frame reads.
  private func scrollMaximum(in update: NativePlayerEngine.Update) throws -> Float? {
    firstScroll(in: try #require(update.frame).snapshot.root)?.scrollMaximum
  }
}
