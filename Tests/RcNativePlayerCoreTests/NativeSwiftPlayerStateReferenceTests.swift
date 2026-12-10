import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// `RcPlayerStateTest` and `RcExpressionMemoTest` cases ported to the one-pass session, each with
/// the Kotlin test's document and expected values.
@Suite struct NativeSwiftPlayerStateReferenceTests {
  private typealias System = NativeSwiftSystemVariables

  // MARK: - Loops

  /// An index id no loop body reads.
  private static let unreadIndexID = 0
  /// A rect width the loop tests never read; only the number of rects counts.
  private static let anyWidth: Float = 10

  /// `RcPlayerStateTest.loopUsesExclusiveUntilDynamicValuesAndAResourceBound`: [10] = 1 by
  /// [11] = 2 until [12] = 7 runs at 1, 3, 5.
  @Test func aLoopStopsBeforeItsDynamicUntil() throws {
    let (fromID, stepID, untilID, indexID) = (10, 11, 12, 20)
    let (from, step, until): (Float, Float, Float) = (1, 2, 7)
    let kotlinPasses: [Float] = [1, 3, 5]
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(fromID, from)
      document.floatConstant(stepID, step)
      document.floatConstant(untilID, until)
      document.root { root in
        root.loop(
          indexID: indexID, from: .variable(fromID), step: .variable(stepID),
          until: .variable(untilID)
        ) { $0.drawRect(widthFrom: indexID) }
      }
    }

    let passes = try session.snapshot().drawnWidths

    #expect(passes == kotlinPasses, "\(passes)")
  }

  /// The same Kotlin test: 0 by 0.00001 until 1, 100 000 passes, is refused.
  @Test func aLoopOfTooManyPassesIsRefused() throws {
    let tinyStep: Float = 0.00001
    let documentBytes = ResolutionTestDocument.data { document in
      document.root { root in
        root.loop(
          indexID: Self.unreadIndexID, from: .literal(0), step: .literal(tinyStep),
          until: .literal(1)
        ) { $0.drawRect(left: .literal(0), top: .literal(0), right: .literal(Self.anyWidth)) }
      }
    }

    let refusal = #expect(throws: NativeSwiftCoreError.self) {
      try NativeSwiftDocumentSession.open(data: documentBytes)
    }

    guard case .malformed(_, let reason) = refusal else {
      Issue.record("expected a malformed-document refusal, got \(refusal as Any)")
      return
    }
    #expect(reason.contains(NativeSwiftDocumentDecoder.loopPassLimitReason), "\(reason)")
  }

  /// The same Kotlin test: 3 by -1 until 0 runs no pass.
  @Test func aDescendingLoopRunsNoPass() throws {
    let (from, step): (Float, Float) = (3, -1)
    let session = try ResolutionTestDocument.session { document in
      document.root { root in
        root.loop(
          indexID: Self.unreadIndexID, from: .literal(from), step: .literal(step),
          until: .literal(0)
        ) { $0.drawRect(left: .literal(0), top: .literal(0), right: .literal(Self.anyWidth)) }
      }
    }

    let passes = try session.snapshot().drawnWidths

    #expect(passes.isEmpty, "\(passes)")
  }

  // MARK: - Actions

  /// Where `anActionLeavesATextAConditionalOrLoopComputesAsTheLastFrameLeftIt` puts its merge.
  enum MergeScope: CaseIterable, Sendable {
    /// `0 == 1`: the branch never runs.
    case falseConditional
    /// From 0 until 0: the body never runs.
    case emptyLoop
  }

  /// `RcPlayerStateTest.anActionLeavesATextAConditionalOrLoopComputesAsTheLastFrameLeftIt`: a
  /// merge in a branch or loop that did not run is not replayed for a click, which sends "initial".
  @Test(arguments: MergeScope.allCases)
  func anActionSendsAScopedTextAsTheFrameLeftIt(scope: MergeScope) throws {
    let (actionNameID, leftID, rightID, mergedID, loopIndexID) = (1, 3, 4, 5, 9)
    let (actionName, initial) = ("ha", "initial")
    let documentBytes = ResolutionTestDocument.data { document in
      document.text(id: actionNameID, actionName)
      document.text(id: leftID, "a")
      document.text(id: rightID, "b")
      document.text(id: mergedID, initial)
      let merge: (Writer) -> Void = { $0.textMerge(into: mergedID, leftID, rightID) }
      switch scope {
      case .falseConditional:
        document.conditional(NativeSwiftConditionalType.equal, .literal(0), .literal(1), merge)
      case .emptyLoop:
        document.loop(
          indexID: loopIndexID, from: .literal(0), step: .literal(1), until: .literal(0), merge)
      }
      document.root { root in
        root.clickableBox { $0.sendText(mergedID, asActionNamed: actionNameID) }
      }
    }

    let events = Result {
      let session = try NativeSwiftDocumentSession.open(data: documentBytes)
      _ = try session.snapshot(timeSeconds: 0)
      return try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    }

    let expected = NativeSwiftEvent.namedAction(name: actionName, value: .text(initial))
    try withKnownIssue("a text merge inside a conditional or loop body refuses the document") {
      let sent = try events.get()
      #expect(sent == [expected], "\(scope): \(sent as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "not yet structurally migrated")
    }
  }

  // MARK: - Float lists and integer expressions

  /// `dynamicFloatListsResolveReferencesUpdateAndResetWhenResized`'s list: an id in the array
  /// region, as Kotlin's 0x200070, of length [7] = 3 with [[8] = 1] = [9] = 12, then 99 = 100.
  private enum DynamicList {
    static let lengthID = 7
    static let indexID = 8
    static let valueID = 9
    /// F10 = A_DEREF of the list at `index`.
    static let dereferenceID = 10
    static let listID = 0x20_0070
    static let length: Float = 3
    static let index: Float = 1
    static let updatedEntryValue: Float = 12
    /// An index past the end of the list, whose update is dropped.
    static let pastTheEndIndex: Float = 99
    static let pastTheEndValue: Float = 100

    static func document(dereference: Bool) -> Data {
      ResolutionTestDocument.data { document in
        document.floatConstant(lengthID, length)
        document.floatConstant(indexID, index)
        document.floatConstant(valueID, updatedEntryValue)
        document.dynamicFloatList(listID, length: .variable(lengthID))
        document.updateDynamicFloatList(
          listID, index: .variable(indexID), value: .variable(valueID))
        document.updateDynamicFloatList(
          listID, index: .literal(pastTheEndIndex), value: .literal(pastTheEndValue))
        if dereference {
          document.floatExpression(
            dereferenceID,
            [.variable(listID), .literal(index), .operation(NativeSwiftFloatOperator.arrayDeref)])
        }
        document.root { _ in }
      }
    }
  }

  /// `RcPlayerStateTest.dynamicFloatListsResolveReferencesUpdateAndResetWhenResized`: the list is
  /// [0, 12, 0]; the update past the end is dropped.
  @Test func aDynamicFloatListResolvesItsReferencedUpdates() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: DynamicList.document(dereference: false))

    let listed = try session.probeFloatList(
      id: DynamicList.listID, dynamic: true, timeSeconds: 0)

    #expect(listed == [0, DynamicList.updatedEntryValue, 0], "\(listed as Any)")
  }

  /// The same Kotlin test's resize to 2: every read replays the list and both updates, so the
  /// list takes the new length and holds [0, 12] (the update at 99 is still dropped). Kotlin's
  /// [0, 0] is not portable: it reapplies only the `RcDynamicFloatList` op, which Swift cannot.
  @Test func aResizedDynamicFloatListTakesTheNewLength() throws {
    let resizedLength: Float = 2
    let session = try NativeSwiftDocumentSession.open(
      data: DynamicList.document(dereference: false))
    _ = try session.probeFloatList(id: DynamicList.listID, dynamic: true, timeSeconds: 0)

    #expect(session.setFloat(resizedLength, forID: DynamicList.lengthID))
    let resized = try session.probeFloatList(
      id: DynamicList.listID, dynamic: true, timeSeconds: 0)

    #expect(resized == [0, DynamicList.updatedEntryValue], "\(resized as Any)")
  }

  /// The same Kotlin test: F10 = A_DEREF of the list at 1 is 12.
  @Test func aDynamicFloatListIsDereferencedByAnExpression() throws {
    let dereferenced = Result {
      try NativeSwiftDocumentSession.open(data: DynamicList.document(dereference: true))
        .probeValues(timeSeconds: 0)
    }

    try withKnownIssue("A_DEREF outside a LayoutCompute body refuses the document") {
      let fromList = try dereferenced.get().floats[DynamicList.dereferenceID]
      #expect(fromList == DynamicList.updatedEntryValue, "\(fromList as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "float expression operator")
    }
  }

  /// `RcPlayerStateTest.integerExpressionsResolveDynamicIdsAndFeedTheIntegerStore`: I8 = [7] + 5
  /// over I7 = 11 is 16.
  @Test func anIntegerExpressionResolvesItsDynamicIDs() throws {
    let (inputID, sumID) = (7, 8)
    let (input, addend) = (11, 5)
    let kotlinSum = 16
    let session = try ResolutionTestDocument.dataOnlySession { document in
      document.integerConstant(inputID, input)
      document.integerExpression(sumID, [.variable(inputID), .literal(addend), .add])
    }

    let sum = try session.probeValues(timeSeconds: 0).integers[sumID]

    #expect(sum == kotlinSum, "\(sum as Any)")
  }

  // MARK: - Colours

  /// `RcPlayerStateTest.replaysColorExpressionsUsedByLayoutModifiers`: black to white at 0.5,
  /// declared in layout content, is unset (0) before the frame and 0xffbababa after it.
  @Test func aColorExpressionInLayoutContentResolvesWithTheFrame() throws {
    let (blackID, whiteID, blendID, boxID) = (7, 8, 30, 2)
    let (black, white): (UInt32, UInt32) = (0xFF00_0000, 0xFFFF_FFFF)
    let fraction: Float = 0.5
    let kotlinBlend: UInt32 = 0xFFBA_BABA
    let session = try ResolutionTestDocument.session { document in
      document.colorConstant(blackID, black)
      document.colorConstant(whiteID, white)
      document.root { root in
        root.box(componentID: boxID) { box in
          box.colorInterpolation(into: blendID, from: blackID, to: whiteID, at: fraction)
        }
      }
    }

    let before = session.currentValues().colors[blendID] ?? 0
    let after = try session.probeValues(timeSeconds: 0).colors[blendID]

    #expect(before == 0, "\(String(before, radix: 16))")
    #expect(after == kotlinBlend, "\(after.map { String($0, radix: 16) } as Any)")
  }

  // MARK: - Component geometry

  /// `componentGeometryPublishesAllEightKindsAndConverges`' document: component 7 bound to
  /// F100 + kind, F200 = [100] / 2, measured 40 x 30. Not Kotlin's: T300, a text that merges
  /// T301 onto itself, shows how many passes a frame ran, one suffix per pass.
  private enum Geometry {
    typealias Kind = NativeSwiftComponentValueType
    static let componentID = 7
    /// F100 + kind holds the component's value of that kind.
    static let firstValueID = 100
    static let halfWidthID = 200
    static let settlePassProbeID = 300
    static let suffixID = 301
    static let probeStart = "a"
    static let suffix = "b"
    static let width: Float = 40
    static let height: Float = 30
    static let sizeKinds = [Kind.width, Kind.height]

    static func document(kinds: [Int]) -> Data {
      ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        for kind in kinds {
          document.componentValue(kind, of: componentID, into: firstValueID + kind)
        }
        document.floatExpression(halfWidthID, [.variable(firstValueID), .literal(2), .divide])
        document.text(id: settlePassProbeID, probeStart)
        document.text(id: suffixID, suffix)
        document.textMerge(into: settlePassProbeID, settlePassProbeID, suffixID)
        document.root { $0.box(componentID: componentID) }
      }
    }

    static func measured(width: Float) -> [Int: NativeSwiftMeasuredSize] {
      [componentID: NativeSwiftMeasuredSize(width: width, height: height)]
    }
  }

  /// `RcPlayerStateTest.componentGeometryPublishesAllEightKindsAndConverges`: the measured size
  /// is published, and F200 = [100] / 2 reads it.
  @Test func componentGeometryPublishesTheMeasuredSize() throws {
    let kotlinHalfWidth: Float = 20
    let session = try NativeSwiftDocumentSession.open(
      data: Geometry.document(kinds: Geometry.sizeKinds))

    _ = try session.snapshot(
      timeSeconds: 0, measuredComponents: Geometry.measured(width: Geometry.width))
    let values = session.currentValues().floats

    let sizes = Geometry.sizeKinds.map { values[Geometry.firstValueID + $0] }
    #expect(sizes == [Geometry.width, Geometry.height], "\(sizes)")
    #expect(values[Geometry.halfWidthID] == kotlinHalfWidth, "\(values)")
  }

  /// The same Kotlin test: stable geometry schedules no second measure pass. Here, a frame whose
  /// measurement did not move runs its steps once, where a moved one reruns them: the first
  /// snapshot moves it from unset, and `probeValues` then runs a frame at the same measurement.
  /// AndroidX's golden `canvasInLayout-selfCounter-none-drawBefore` steps twice on that first frame.
  @Test func stableComponentGeometryRunsNoSettlePass() throws {
    func probe(afterPasses passes: Int) -> String {
      Geometry.probeStart + String(repeating: Geometry.suffix, count: passes)
    }
    let session = try NativeSwiftDocumentSession.open(
      data: Geometry.document(kinds: Geometry.sizeKinds))

    _ = try session.snapshot(
      timeSeconds: 0, measuredComponents: Geometry.measured(width: Geometry.width))
    let moved = session.currentValues().texts[Geometry.settlePassProbeID]
    let stable = try session.probeValues(timeSeconds: 0).texts[Geometry.settlePassProbeID]

    #expect(moved == probe(afterPasses: 2), "\(moved as Any)")
    #expect(stable == probe(afterPasses: 1), "\(stable as Any)")
  }

  /// The same Kotlin test: a wider measurement republishes the width and F200 follows, 20.5.
  @Test func aWiderComponentRepublishesItsWidth() throws {
    let widerWidth: Float = 41
    let kotlinWiderHalfWidth: Float = 20.5
    let session = try NativeSwiftDocumentSession.open(
      data: Geometry.document(kinds: Geometry.sizeKinds))
    _ = try session.snapshot(
      timeSeconds: 0, measuredComponents: Geometry.measured(width: Geometry.width))

    _ = try session.snapshot(
      timeSeconds: 0, measuredComponents: Geometry.measured(width: widerWidth))
    let wider = session.currentValues().floats

    #expect(wider[Geometry.firstValueID] == widerWidth, "\(wider)")
    #expect(wider[Geometry.halfWidthID] == kotlinWiderHalfWidth, "\(wider)")
  }

  /// The same Kotlin test: all eight kinds of `RcComponentGeometry(40, 30, 2, 3, 12, 13)` read
  /// [40, 30, 2, 3, 12, 13, 40, 30]. Its later content size, 75 x 80, is not ported.
  @Test func componentGeometryPublishesEveryKind() throws {
    typealias Kind = NativeSwiftComponentValueType
    let localX: Float = 2
    let localY: Float = 3
    let rootX: Float = 12
    let rootY: Float = 13
    let kotlinEveryKind = [
      Geometry.width, Geometry.height, localX, localY, rootX, rootY, Geometry.width,
      Geometry.height,
    ]
    let everyKind = Array(Kind.width...Kind.contentHeight)

    let session = Result {
      try NativeSwiftDocumentSession.open(data: Geometry.document(kinds: everyKind))
    }

    try withKnownIssue(
      """
      the open refuses every component value kind but width and height, and a host \
      measurement carries no local or root position
      """
    ) {
      let opened = try session.get()
      _ = try opened.snapshot(
        timeSeconds: 0, measuredComponents: Geometry.measured(width: Geometry.width))
      let values = opened.currentValues().floats
      let published = everyKind.map { values[Geometry.firstValueID + $0] }
      #expect(published == kotlinEveryKind, "\(published)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "component value type")
    }
  }

  // MARK: - Clock reads

  /// `RcPlayerStateTest.aLookupThatSwitchesToAConstantNoLongerReadsTheClock`'s document: F23
  /// looked up in map 11 (F6 = CONTINUOUS_SEC) or map 12 (F5 = 21.5).
  private enum ClockLookup {
    static let (keyID, constantID, pulseID, pulseMapID, constantMapID, outputID) = (
      3, 5, 6, 11, 12, 23
    )
    static let (key, constant): (String, Float) = ("value", 21.5)

    static func document(lookingUpIn mapID: Int) -> Data {
      ResolutionTestDocument.data { document in
        document.text(id: keyID, key)
        document.floatConstant(constantID, constant)
        document.floatExpression(pulseID, [.variable(System.continuousSeconds)])
        document.floatMap(into: pulseMapID, key: key, valueID: pulseID)
        document.floatMap(into: constantMapID, key: key, valueID: constantID)
        document.dataMapLookup(into: outputID, map: mapID, keyTextID: keyID)
        document.root { $0.drawRect(widthFrom: outputID) }
      }
    }
  }

  /// The same Kotlin test: F23 looked up in the pulse's map reads the clock, so the frame asks
  /// for continuous frames and draws CONTINUOUS_SEC at `EPOCH_MILLIS` and half a second later.
  @Test func aLookupOfTheClockMovesWithTheClock() throws {
    let halfSecond: Float = 0.5
    let halfSecondMillis = Int64(
      halfSecond * Float(NativeSwiftDocumentSession.millisecondsPerSecond))
    let session = try NativeSwiftDocumentSession.open(
      data: ClockLookup.document(lookingUpIn: ClockLookup.pulseMapID))

    let first = try session.snapshot(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis))
    let later = try session.snapshot(
      timeSeconds: Double(halfSecond),
      wallClock: NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis + halfSecondMillis)
    ).drawnWidths

    #expect(first.needsContinuousFrames, "the copy of the pulse did not read the clock")
    #expect(first.drawnWidths == [KotlinReference.continuousSeconds], "\(first.drawnWidths)")
    #expect(later == [KotlinReference.continuousSeconds + halfSecond], "\(later)")
  }

  /// The same Kotlin test: F23 looked up in the constant's map draws 21.5 and reads no clock.
  @Test func aLookupOfAConstantDoesNotReadTheClock() throws {
    let steady = try NativeSwiftDocumentSession.open(
      data: ClockLookup.document(lookingUpIn: ClockLookup.constantMapID)
    ).snapshot()

    #expect(steady.drawnWidths == [ClockLookup.constant], "\(steady.drawnWidths)")
    withKnownIssue("continuous frames follow every declared clock read, not what the frame read") {
      #expect(!steady.needsContinuousFrames, "the constant still read the clock")
    }
  }

  // MARK: - RcExpressionMemoTest

  /// `RcExpressionMemoTest.anExpressionWhoseInputsStoodStillStillReadsThem` and
  /// `anInputThatMovedIsEvaluatedAgain`: F43 = [42] * 2 over F42 = 3 draws 6 twice, and the draw
  /// still depends on 42: a move to 5 draws 10.
  @Test func anExpressionWhoseInputsStoodStillStillDependsOnThem() throws {
    let (inputID, doubledID) = (42, 43)
    let (initialInput, movedInput): (Float, Float) = (3, 5)
    let (kotlinDoubled, kotlinMovedDoubled): (Float, Float) = (6, 10)
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(inputID, initialInput)
      document.floatExpression(doubledID, [.variable(inputID), .literal(2), .multiply])
      document.root { $0.drawRect(widthFrom: doubledID) }
    }

    let first = try session.snapshot(timeSeconds: 0).drawnWidths
    let stoodStill = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(session.setFloat(movedInput, forID: inputID))
    let moved = try session.snapshot(timeSeconds: 0).drawnWidths

    #expect(first == [kotlinDoubled] && stoodStill == [kotlinDoubled], "\(first) \(stoodStill)")
    #expect(moved == [kotlinMovedDoubled], "\(moved)")
  }
}

extension Writer {
  /// A zero-filled `DynamicFloatList` of `length` entries.
  fileprivate func dynamicFloatList(_ listID: Int, length: FloatWord) {
    u8(NativeSwiftWireOpcode.dynamicFloatList).int(listID).int(length.wireWord)
  }

  /// `UpdateDynamicFloatList`: entry `index` of the list becomes `value`.
  fileprivate func updateDynamicFloatList(_ listID: Int, index: FloatWord, value: FloatWord) {
    u8(NativeSwiftWireOpcode.updateDynamicFloatList).int(listID).int(index.wireWord)
      .int(value.wireWord)
  }

  /// A component value: `valueID` holds `componentID`'s geometry of `kind`
  /// (`NativeSwiftComponentValueType`).
  fileprivate func componentValue(_ kind: Int, of componentID: Int, into valueID: Int) {
    u8(NativeSwiftWireOpcode.componentValue).int(kind).int(componentID).int(valueID)
  }
}
