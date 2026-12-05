#if canImport(UIKit)
  import Foundation
  import Testing
  import RcNativePlayerTestDocuments
  import UIKit

  @_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// What a reopened session carries over (`writtenNamedValues()`), for every type a host can
  /// write and by exact identity, what a retry and the first-frame check do with it, and what the
  /// fallback open of a reopen costs. No sleeps; waits poll with a failing deadline.
  @MainActor @Suite(.serialized) struct NativeNamedValueCarryTests {
    private func open(
      _ values: [(name: String, value: NativeSwiftNamedValue)] = []
    ) async throws -> NativePlayerEngine {
      try await NativePlayerEngine.open(
        data: NativeTestDocuments.everyHostType(), maximumDocumentBytes: 1 << 20,
        namedValues: values
      ).0
    }

    private func written(
      _ engine: NativePlayerEngine
    ) async -> [String: NativeSwiftNamedValue] {
      var result: [String: NativeSwiftNamedValue] = [:]
      for (name, value) in await engine.writtenNamedValues() where name != "computed" {
        result[name] = value
      }
      return result
    }

    /// Every host-writable type round-trips through two reopens unchanged: nothing lost,
    /// duplicated or converted.
    @Test func everyTypeIsCarriedThroughTwoReopens() async throws {
      let first = try await open()
      #expect(await written(first).isEmpty)
      _ = try await first.apply(.setNamed("f", value: .float(2.5)))
      _ = try await first.apply(.setNamed("c", value: .color(0xFF00_FF00)))
      _ = try await first.apply(.setNamed("b", value: .integer(1)))
      _ = try await first.apply(.setNamed("s", value: .text("hello")))
      _ = try await first.apply(.setNamed("i", value: .integer(7)))
      let expected: [String: NativeSwiftNamedValue] = [
        "f": .float(2.5), "c": .color(0xFF00_FF00), "b": .integer(1), "s": .text("hello"),
        "i": .integer(7),
      ]
      #expect(await written(first) == expected)
      let second = try await open(await first.writtenNamedValues())
      #expect(await written(second) == expected)
      let third = try await open(await second.writtenNamedValues())
      #expect(await written(third) == expected)
    }

    /// A value written back to the document's initial value is carried as any written value is
    /// (harmless: the same value), so a value an earlier reopen left out for that name is known to
    /// be replaced.
    @Test func aValueWrittenBackToItsInitialValueIsHarmless() async throws {
      let first = try await open()
      _ = try await first.apply(.setNamed("i", value: .integer(3)))
      _ = try await first.apply(.setNamed("s", value: .text("a")))
      _ = try await first.apply(.setNamed("f", value: .float(2.5)))
      _ = try await first.apply(.setNamed("f", value: .float(1.5)))
      let carried = await written(first)
      #expect(carried == ["i": .integer(3), "s": .text("a"), "f": .float(1.5)])
      let prepared = try NativeSwiftPreparedDocument.decode(
        data: NativeTestDocuments.everyHostType())
      let (second, _) = try await NativePlayerEngine.open(
        prepared: prepared, startingValues: await first.carriedNamedValues())
      #expect(await written(second) == carried)
    }

    @Test func anEqualFloatWriteCreatesNoCarriedOverride() async throws {
      let session = try await open()
      _ = try await session.apply(.setNamed("f", value: .float(1.5)))
      #expect(await written(session).isEmpty)
    }

    /// A named string the document computes (TextFromFloat) is never written, so it is not
    /// carried: the next session's frames recompute it.
    @Test func aDocumentComputedValueIsNotReportedAsWritten() async throws {
      let first = try await open()
      _ = try await first.frame(at: 0, wallClock: nil)
      let names = await first.writtenNamedValues().map(\.name)
      #expect(!names.contains("computed"), "computed value reported as written: \(names)")
    }

    /// A stale computed value handed to a reopened session is recomputed in its first frame.
    @Test func aStaleComputedValueIsRecomputedInTheReopenedSession() async throws {
      let second = try await open([(name: "computed", value: .text("stale"))])
      let computed = await second.writtenNamedValues().first { $0.name == "computed" }?.value
      #expect(computed != .text("stale"), "\(String(describing: computed))")
    }

    // MARK: - Identity, retries and the first frame's events

    /// An integer a float write reached (the two views share an id; the integer view holds the
    /// float truncated) is carried with both views, not as the truncated integer alone.
    @Test func anIntegerAFloatWriteReachedIsCarriedWithBothViews() async throws {
      let data = NativeTestDocuments.everyHostType()
      let first = try NativeSwiftDocumentSession.open(data: data)
      let id = try #require(first.namedVariableID("i"))
      #expect(first.setFloat(2.75, forID: id))
      let carried = first.writtenNamedValues()
      #expect(carried.map(\.name) == ["i"])
      #expect(carried.map(\.value) == [.integer(2, float: 2.75)])
      let (second, _) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: 1 << 20, namedValues: carried)
      #expect(await second.writtenNamedValues().map(\.value) == [.integer(2, float: 2.75)])
    }

    /// A later value of a name replaces every earlier one, an equal integer included: a value
    /// left out of the last session (it broke a limit) is replaced by the integer the host then
    /// wrote. Two later values of one name are both kept, in order, so the newer is applied last.
    @Test func aLaterValueReplacesEveryEarlierOneOfItsName() {
      typealias Value = NativeStartingValue
      let leftOut = [
        Value(name: "level", namedValue: .integer(3, float: 3.5)),
        Value(name: "s", namedValue: .text("a")),
      ]
      let written = Value(name: "level", namedValue: .integer(3))
      #expect(Value.merging(leftOut, with: [written]) == [leftOut[1], written])
      let twice = [
        Value(name: "level", namedValue: .integer(3)),
        Value(name: "level", namedValue: .integer(5)),
      ]
      #expect(Value.merging(leftOut, with: twice) == [leftOut[1]] + twice)
    }

    /// Kotlin's `setInteger` returns early for an unchanged integer, so a host seed equal to the
    /// integer a reopen carries keeps the float a float write gave it. The native player applies
    /// the seed in place of the carried value instead: a seed cannot tell a carried value the
    /// session held from one a limit left out, which must be replaced.
    @Test func aSeedEqualToTheCarriedIntegerKeepsTheCarriedFloat() {
      typealias Value = NativeStartingValue
      let carried = [Value(name: "i", namedValue: .integer(2, float: 2.5))]
      withKnownIssue("the seed replaces the carried value, float view included") {
        let seed = [Value(name: "i", namedValue: .integer(2))]
        #expect(Value.merging(carried, with: seed) == carried)
      }
    }

    /// A value carried by its declared name lands in that variable, not in the one the host's
    /// name rule would pick: with both "foo" and "USER:foo" declared, a host's "foo" means
    /// "USER:foo", but the carried "foo" is the bare variable the document wrote.
    @Test func aCarriedValueLandsInTheVariableItCameFrom() async throws {
      let data = NativeTestDocuments.bareAndUserFoo()
      let first = try NativeSwiftDocumentSession.open(data: data)
      // A document's own write by id, as a scroll gesture moves its value.
      #expect(first.setFloat(2, forID: 600))
      let carried = first.writtenNamedValues()
      try #require(carried.map(\.name) == ["foo"])
      let (second, _) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: 1 << 20, namedValues: carried)
      let reopened = await second.writtenNamedValues()
      #expect(reopened.map(\.name) == ["foo"], "landed in \(reopened.map(\.name))")
      #expect(reopened.map(\.value) == [.float(2)])
    }

    private func settled(
      _ view: RemoteComposeNativePlayerView, _ what: String = "the player settles"
    ) async throws {
      try await waitUntil(what, within: 120) { !view.isOpeningDocument && !view.isBusy }
    }

    private func labelText(in view: UIView) -> String? {
      var pending: [UIView] = [view]
      while !pending.isEmpty {
        let next = pending.removeFirst()
        if let component = next as? NativeComponentView,
          let found = component.descendant(withID: NativeTestDocuments.labelID)
        {
          var labels: [UIView] = [found]
          while !labels.isEmpty {
            let candidate = labels.removeFirst()
            if let label = candidate as? UILabel { return label.text }
            labels.append(contentsOf: candidate.subviews)
          }
          return nil
        }
        pending.append(contentsOf: next.subviews)
      }
      return nil
    }

    /// A retry of the same bytes out of a failed session keeps what the session held except the
    /// writes that failed it: the write that failed it is not applied again (and reported again)
    /// on every retry.
    @Test func aRetryOutOfAFailedSessionDoesNotReplayTheValueThatFailedIt() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      var limits = RemoteComposeNativeExecutionLimits.default
      limits.maximumTextBytes = NativeTestDocuments.textLimitBytes
      let view = RemoteComposeNativePlayerView(
        data: NativeTestDocuments.label(), executionLimits: limits, resourceResolver: nil,
        onError: { errors.append($0) })
      try await settled(view, "the document opens")
      #expect(
        await view.submit(
          .text(NativeTestDocuments.overLimitText()), for: NativeTestDocuments.labelName)
          == .refused)
      try #require(errors.count == 1, "\(errors)")

      view.load(NativeTestDocuments.label())
      try await settled(view, "the retry settles")
      #expect(errors.count == 1, "the failed write was replayed: \(errors)")
      #expect(labelText(in: view) == NativeTestDocuments.labelInitial)
      #expect(await view.submit(.text("Ready"), for: NativeTestDocuments.labelName) == .accepted)
    }

    @Test(arguments: [false, true])
    func aRefusedFloatWriteRetainsThePreviousOwnerAcrossReopen(wasPinned: Bool) async throws {
      let inputName = "input"
      let widthName = "drawWidth"
      let inputID = 650
      let widthID = 651
      let initialWidth: Float = 10
      let acceptedWidth: Float = 30
      let nextInput: Float = 20
      let maximumCoordinate: Double = 200
      let refusedWidth = Float(maximumCoordinate) + 1
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: 100, height: 100)
      wire.u8(Op.dataFloat).int(inputID).float(initialWidth)
      wire.u8(Op.animatedFloat).int(widthID).int(1).int(NativeTestWire.reference(inputID))
      wire.named(inputID, NativeTestWire.NamedType.float, inputName)
      wire.named(widthID, NativeTestWire.NamedType.float, widthName)
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutCanvas).int(2).int(-1)
      wire.u8(Op.layoutCanvasContent).int(3)
      wire.u8(Op.drawRect).float(0).float(0).int(NativeTestWire.reference(widthID)).float(
        initialWidth)
      for _ in 0..<3 { wire.u8(Op.containerEnd) }

      var limits = RemoteComposeNativeExecutionLimits.default
      limits.maximumCoordinateMagnitude = maximumCoordinate
      var errors: [RemoteComposeNativePlayerError] = []
      let view = RemoteComposeNativePlayerView(
        data: wire.data, executionLimits: limits, resourceResolver: nil,
        onError: { errors.append($0) })
      try await settled(view)
      if wasPinned {
        #expect(await view.setFloat(acceptedWidth, for: widthName))
      }

      #expect(await view.submit(.float(refusedWidth), for: widthName) == .refused)
      try #require(errors.count == 1)
      view.load(wire.data)
      try await settled(view, "the retry settles")
      #expect(errors.count == 1)
      #expect(await view.setFloat(nextInput, for: inputName))
      let afterRetry = await view.writtenNamedValues().first { $0.name == widthName }
      #expect(afterRetry?.value == (wasPinned ? .float(acceptedWidth) : nil))
    }

    /// A starting value is checked against the first frame's whole budget, events included: one
    /// that fits the document but not the document and its events is left out and reported, and
    /// the session opens and takes writes, rather than failing while holding the value.
    @Test func aStartingValueThatBreaksTheBudgetWithTheFirstFramesEventsIsLeftOut() async throws {
      let data = NativeTestDocuments.labelWithAFrameHaptic()
      let long = NativeTestDocuments.overLimitText()
      let (probe, frame) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: 1 << 20,
        namedValues: [(name: NativeTestDocuments.labelName, value: .text(long))])
      _ = probe
      try #require(frame.effects.count == 1, "\(frame.effects)")
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .default)
      var limits = RemoteComposeNativeExecutionLimits.default
      // The document with the long label fits exactly; its haptic does not.
      limits.maximumFrameWork = model.executionBudget.work
      var errors: [RemoteComposeNativePlayerError] = []
      let view = RemoteComposeNativePlayerView(
        data: data, executionLimits: limits, resourceResolver: nil,
        onError: { errors.append($0) })
      try await settled(view, "the document opens")
      try #require(errors.isEmpty, "\(errors)")
      view.namedValueSeed = { [(name: NativeTestDocuments.labelName, value: .text(long))] }

      view.configureHostDensity(2)
      try await waitUntil("the reopen settles", within: 120) {
        !view.isOpeningDocument && !view.isBusy && !errors.isEmpty
      }
      #expect(errors.count == 1, "\(errors)")
      #expect(!isShowingTheErrorLabel(view), "the reopened session failed")
      #expect(labelText(in: view) == NativeTestDocuments.labelInitial)
      #expect(await view.submit(.text("Ready"), for: NativeTestDocuments.labelName) == .accepted)
    }

    /// A seeded value replaces the carried value of the same name outright: the replaced one is
    /// neither applied nor judged, so it cannot be reported as left out.
    @Test func aCarriedValueTheSeedReplacesIsNotReported() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let view = RemoteComposeNativePlayerView(
        data: NativeTestDocuments.label(), resourceResolver: nil, onError: { errors.append($0) })
      try await settled(view, "the document opens")
      let long = NativeTestDocuments.overLimitText()
      #expect(await view.submit(.text(long), for: NativeTestDocuments.labelName) == .accepted)
      view.namedValueSeed = {
        [
          (name: NativeTestDocuments.labelName, value: .text("ok")),
          (name: NativeTestDocuments.titleName, value: .text(long)),
        ]
      }
      var limits = RemoteComposeNativeExecutionLimits.default
      limits.maximumTextBytes = NativeTestDocuments.textLimitBytes
      view.configureExecutionLimits(limits)
      try await waitUntil("the reopen settles", within: 120) {
        !view.isOpeningDocument && !view.isBusy && !errors.isEmpty
      }
      #expect(errors.count == 1, "only the long title is left out: \(errors)")
      #expect(labelText(in: view) == "ok")
    }

    /// Whether the player shows its error label: its own label, not one inside the document.
    private func isShowingTheErrorLabel(_ view: RemoteComposeNativePlayerView) -> Bool {
      view.subviews.contains { ($0 as? UILabel)?.isHidden == false }
    }

    // MARK: - Cost of the fallback open (R5)

    /// The first-frame models a reopen with `count` seeded values starts building, and how many
    /// of them on the main thread.
    private func reopenBuilds(count: Int, withBadValue: Bool) async throws -> (
      builds: Int, onMain: Int
    ) {
      var limits = RemoteComposeNativeExecutionLimits.default
      limits.maximumTextBytes = NativeTestDocuments.textLimitBytes
      let view = RemoteComposeNativePlayerView(
        data: NativeTestDocuments.manyIntegers(count: count, withLabel: true),
        executionLimits: limits,
        resourceResolver: nil, onError: { _ in })
      try await waitUntil("the document opens", within: 120) {
        !view.isOpeningDocument && !view.isBusy
      }
      var seed: [(name: String, value: RemoteComposeNativeNamedValue)] = (0..<count).map {
        (name: "n\($0)", value: .integer(NativeSwiftVisibility.visible))
      }
      if withBadValue {
        // Last, so a search that peels values off one at a time would reach it last.
        seed.append(
          (name: NativeTestDocuments.labelName, value: .text(NativeTestDocuments.overLimitText())))
      }
      view.namedValueSeed = { seed }
      let builds = NativeModelBuildCount()
      view.onFirstFrameModelBuilt = { builds.record(onMainThread: Thread.isMainThread) }
      var opened = false
      view.onSessionOpened = { opened = true }
      view.configureHostDensity(2)
      try await waitUntil("the reopen opens", within: 120) { opened }
      return builds.counts
    }

    /// The fallback open's cost (R5), counted rather than timed: a clean reopen builds one
    /// first-frame model; one bad value among `n` costs at most `2 + 2 * ceil(log2 n)` attempts
    /// (the seeded one, the unseeded one, and two per halving), not about `n`; and none of them is
    /// built on the main thread, which a 200-name document would otherwise block once per attempt.
    @Test func theFallbackOpenIsBoundedAndOffTheMainThread() async throws {
      let count = 200
      let clean = try await reopenBuilds(count: count, withBadValue: false)
      #expect(clean.builds == 1, "clean reopen: \(clean)")
      let bad = try await reopenBuilds(count: count, withBadValue: true)
      let values = count + 1
      let bound = 2 + 2 * Int((log2(Double(values))).rounded(.up))
      #expect(bad.builds > 2 && bad.builds <= bound, "one bad value: \(bad), bound \(bound)")
      #expect(clean.onMain == 0 && bad.onMain == 0, "clean \(clean), one bad value \(bad)")
    }
  }

  /// Counts the hook's calls from whichever thread makes them.
  private final class NativeModelBuildCount: @unchecked Sendable {
    private let lock = NSLock()
    private var builds = 0
    private var onMain = 0

    func record(onMainThread: Bool) {
      lock.lock()
      defer { lock.unlock() }
      builds += 1
      if onMainThread { onMain += 1 }
    }

    var counts: (builds: Int, onMain: Int) {
      lock.lock()
      defer { lock.unlock() }
      return (builds, onMain)
    }
  }
#endif
