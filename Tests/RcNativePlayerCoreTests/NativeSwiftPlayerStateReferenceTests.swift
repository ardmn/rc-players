import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// `RcPlayerStateTest` and `RcExpressionMemoTest` cases ported to the one-pass session, each with
/// the Kotlin test's document and expected values.
@Suite struct NativeSwiftPlayerStateReferenceTests {
  private typealias System = NativeSwiftSystemVariables

  // MARK: - Loops

  /// `RcPlayerStateTest.loopUsesExclusiveUntilDynamicValuesAndAResourceBound`: [10] = 1 by
  /// [11] = 2 until [12] = 7 runs at 1, 3, 5; 100 000 passes are refused; 3 until 0 runs none.
  @Test func aLoopStopsBeforeItsDynamicUntilAndHasAPassBound() throws {
    let (fromID, stepID, untilID, indexID) = (10, 11, 12, 20)
    let (from, step, until): (Float, Float, Float) = (1, 2, 7)
    let unreadIndexID = 0
    let (tinyStep, descendingFrom, descendingStep): (Float, Float, Float) = (0.00001, 3, -1)
    let anyWidth: Float = 10
    let dynamicLoop = ResolutionTestDocument.data { document in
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
    let tooManyPasses = ResolutionTestDocument.data { document in
      document.root { root in
        root.loop(
          indexID: unreadIndexID, from: .literal(0), step: .literal(tinyStep), until: .literal(1)
        ) { $0.drawRect(left: .literal(0), top: .literal(0), right: .literal(anyWidth)) }
      }
    }
    let descending = ResolutionTestDocument.data { document in
      document.root { root in
        root.loop(
          indexID: unreadIndexID, from: .literal(descendingFrom), step: .literal(descendingStep),
          until: .literal(0)
        ) { $0.drawRect(left: .literal(0), top: .literal(0), right: .literal(anyWidth)) }
      }
    }

    let passes = try NativeSwiftDocumentSession.open(data: dynamicLoop).snapshot().drawnWidths
    let refusal = #expect(throws: NativeSwiftCoreError.self) {
      try NativeSwiftDocumentSession.open(data: tooManyPasses)
    }
    let noPasses = try NativeSwiftDocumentSession.open(data: descending).snapshot().drawnWidths

    #expect(passes == [1, 3, 5], "\(passes)")
    #expect("\(refusal as Any)".contains("Loop exceeds"), "\(refusal as Any)")
    #expect(noPasses.isEmpty, "\(noPasses)")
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
      let merge: (Writer) -> Void = { $0.textMerge(mergedID, leftID, rightID) }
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

  /// `RcPlayerStateTest.dynamicFloatListsResolveReferencesUpdateAndResetWhenResized`: a list of
  /// length [7] = 3 with [[8] = 1] = [9] = 12 is [0, 12, 0]; resized to 2 it is [0, 0].
  @Test func aDynamicFloatListResolvesReferencesAndResetsWhenResized() throws {
    let (lengthID, indexID, valueID, dereferenceID) = (7, 8, 9, 10)
    // An id in the array region, as Kotlin's 0x200070.
    let listID = 0x20_0070
    let (length, index, value, resizedLength): (Float, Float, Float, Float) = (3, 1, 12, 2)
    let (pastTheEndIndex, pastTheEndValue): (Float, Float) = (99, 100)
    let listDocument = { (dereference: Bool) in
      ResolutionTestDocument.data { document in
        document.floatConstant(lengthID, length)
        document.floatConstant(indexID, index)
        document.floatConstant(valueID, value)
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
    let session = try NativeSwiftDocumentSession.open(data: listDocument(false))
    let dereferenced = Result {
      try NativeSwiftDocumentSession.open(data: listDocument(true)).probeValues(timeSeconds: 0)
    }

    let listed = try session.probeFloatList(id: listID, dynamic: true, timeSeconds: 0)
    #expect(session.setFloat(resizedLength, forID: lengthID))
    let resized = try session.probeFloatList(id: listID, dynamic: true, timeSeconds: 0)

    #expect(listed == [0, value, 0], "\(listed as Any)")
    withKnownIssue("Swift replays every update on each read; Kotlin's resized list keeps none") {
      #expect(resized == [0, 0], "Kotlin [0, 0]; Swift \(resized as Any)")
    }
    try withKnownIssue("A_DEREF outside a LayoutCompute body refuses the document") {
      let fromList = try dereferenced.get().floats[dereferenceID]
      #expect(fromList == value, "\(fromList as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "float expression operator")
    }
  }

  /// `RcPlayerStateTest.integerExpressionsResolveDynamicIdsAndFeedTheIntegerStore`: I8 = [7] + 5
  /// over I7 = 11 is 16.
  @Test func anIntegerExpressionResolvesItsDynamicIDs() throws {
    let (inputID, sumID) = (7, 8)
    let (input, addend) = (11, 5)
    let session = try ResolutionTestDocument.dataOnlySession { document in
      document.integerConstant(inputID, input)
      document.integerExpression(sumID, [.variable(inputID), .literal(addend), .add])
    }

    let sum = try session.probeValues(timeSeconds: 0).integers[sumID]

    #expect(sum == 16, "\(sum as Any)")
  }

  // MARK: - Colours

  /// `RcPlayerStateTest.replaysColorExpressionsUsedByLayoutModifiers`: black to white at 0.5,
  /// declared in layout content, is unset (0) before the frame and 0xffbababa after it.
  @Test func aColorExpressionInLayoutContentResolvesWithTheFrame() throws {
    let (blackID, whiteID, blendID, boxID) = (7, 8, 30, 2)
    let (black, white): (UInt32, UInt32) = (0xFF00_0000, 0xFFFF_FFFF)
    let fraction: Float = 0.5
    let session = try ResolutionTestDocument.session { document in
      document.colorConstant(blackID, black)
      document.colorConstant(whiteID, white)
      document.root { root in
        root.box(componentID: boxID) { box in
          box.colorInterpolation(blendID, from: blackID, to: whiteID, at: fraction)
        }
      }
    }

    let before = session.currentValues().colors[blendID] ?? 0
    let after = try session.probeValues(timeSeconds: 0).colors[blendID]

    #expect(before == 0, "\(String(before, radix: 16))")
    #expect(after == 0xFFBA_BABA, "\(after.map { String($0, radix: 16) } as Any)")
  }

  // MARK: - Component geometry

  /// `RcPlayerStateTest.componentGeometryPublishesAllEightKindsAndConverges`: component 7 bound
  /// to F100 + kind, F200 = [100] / 2; measured 40 x 30, then 41 wide.
  @Test func componentGeometryPublishesEveryKindAndConverges() throws {
    typealias Kind = NativeSwiftComponentValueType
    let componentID = 7
    let (firstValueID, halfWidthID) = (100, 200)
    let (width, height, widerWidth): (Float, Float, Float) = (40, 30, 41)
    let geometryDocument = { (kinds: [Int]) in
      ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        for kind in kinds {
          document.componentValue(kind, of: componentID, into: firstValueID + kind)
        }
        document.floatExpression(halfWidthID, [.variable(firstValueID), .literal(2), .divide])
        document.root { $0.box(componentID: componentID) }
      }
    }
    let sizeKinds = [Kind.width, Kind.height]
    let everyKind = Result {
      try NativeSwiftDocumentSession.open(
        data: geometryDocument(Array(Kind.width...Kind.contentHeight)))
    }
    let session = try NativeSwiftDocumentSession.open(data: geometryDocument(sizeKinds))
    let measured = { (width: Float) in
      [componentID: NativeSwiftMeasuredSize(width: width, height: height)]
    }

    _ = try session.snapshot(timeSeconds: 0, measuredComponents: measured(width))
    let first = session.currentValues().floats
    _ = try session.snapshot(timeSeconds: 0, measuredComponents: measured(width))
    let same = session.currentValues().floats
    _ = try session.snapshot(timeSeconds: 0, measuredComponents: measured(widerWidth))
    let wider = session.currentValues().floats

    let sizes = sizeKinds.map { first[firstValueID + $0] }
    #expect(sizes == [width, height], "\(sizes)")
    #expect(first[halfWidthID] == 20, "\(first[halfWidthID] as Any)")
    #expect(same == first, "stable geometry must converge")
    #expect(wider[firstValueID] == widerWidth && wider[halfWidthID] == 20.5, "\(wider)")
    try withKnownIssue("only width and height component values are decoded") {
      _ = try everyKind.get()
    } matching: {
      ResolutionTestDocument.isRefusal($0, "component value type")
    }
  }

  // MARK: - Clock reads

  /// `RcPlayerStateTest.aLookupThatSwitchesToAConstantNoLongerReadsTheClock`: F23 looked up in
  /// map 11 (F6 = CONTINUOUS_SEC) reads the clock; looked up in map 12 (F5 = 21.5) it does not.
  @Test func aLookupOfAConstantDoesNotReadTheClock() throws {
    let (keyID, constantID, pulseID, pulseMapID, constantMapID, outputID) = (3, 5, 6, 11, 12, 23)
    let (key, constant): (String, Float) = ("value", 21.5)
    let lookupDocument = { (mapID: Int) in
      ResolutionTestDocument.data { document in
        document.text(id: keyID, key)
        document.floatConstant(constantID, constant)
        document.floatExpression(pulseID, [.variable(System.continuousSeconds)])
        document.floatMap(pulseMapID, key: key, valueID: pulseID)
        document.floatMap(constantMapID, key: key, valueID: constantID)
        document.dataMapLookup(outputID, map: mapID, keyTextID: keyID)
        document.root { $0.drawRect(widthFrom: outputID) }
      }
    }

    let pulse = try NativeSwiftDocumentSession.open(data: lookupDocument(pulseMapID)).snapshot()
    let steady = try NativeSwiftDocumentSession.open(data: lookupDocument(constantMapID))
      .snapshot()

    #expect(pulse.needsContinuousFrames, "the copy of the pulse did not read the clock")
    #expect(steady.drawnWidths == [constant], "\(steady.drawnWidths)")
    withKnownIssue("continuous frames follow every declared clock read, not what the frame read") {
      #expect(!steady.needsContinuousFrames, "the constant still read the clock")
    }
  }

  // MARK: - RcExpressionMemoTest

  /// `RcExpressionMemoTest.anExpressionWhoseInputsStoodStillStillReadsThem`: F43 = [42] * 2 over
  /// F42 = 3 draws 6 twice, and the draw still depends on 42: a move to 5 draws 10.
  @Test func anExpressionWhoseInputsStoodStillStillDependsOnThem() throws {
    let (inputID, doubledID) = (42, 43)
    let (initialInput, movedInput): (Float, Float) = (3, 5)
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(inputID, initialInput)
      document.floatExpression(doubledID, [.variable(inputID), .literal(2), .multiply])
      document.root { $0.drawRect(widthFrom: doubledID) }
    }

    let first = try session.snapshot(timeSeconds: 0).drawnWidths
    let stoodStill = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(session.setFloat(movedInput, forID: inputID))
    let moved = try session.snapshot(timeSeconds: 0).drawnWidths

    #expect(first == [6] && stoodStill == [6], "\(first) \(stoodStill)")
    #expect(moved == [10], "\(moved)")
  }
}

extension Writer {
  /// An ascending loop whose bounds and step are float words, so they can name values.
  fileprivate func loop(
    indexID: Int, from: FloatWord, step: FloatWord, until: FloatWord,
    _ body: (Writer) -> Void
  ) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.loopStart).int(indexID).int(from.wireWord).int(step.wireWord)
        .int(until.wireWord)
    }
  }

  fileprivate func textMerge(_ outputID: Int, _ firstID: Int, _ secondID: Int) {
    u8(NativeSwiftWireOpcode.textMerge).int(outputID).int(firstID).int(secondID)
  }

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

  /// `ColorExpression` `idIDInterpolate`: the colours at two ids blended `at` a fraction.
  fileprivate func colorInterpolation(_ outputID: Int, from: Int, to: Int, at fraction: Float) {
    u8(NativeSwiftWireOpcode.colorExpressions).int(outputID)
      .int(NativeSwiftColorExpressionMode.idIDInterpolate).int(from).int(to).float(fraction)
  }

  /// A data map of one float entry, `key` to `[valueID]`.
  fileprivate func floatMap(_ mapID: Int, key: String, valueID: Int) {
    let keyBytes = Array(key.utf8)
    let entryCount = 1
    u8(NativeSwiftWireOpcode.idMap).int(mapID).int(entryCount).int(keyBytes.count)
      .raw(Data(keyBytes)).u8(NativeSwiftDataMapType.float).int(valueID)
  }

  /// `DataMapLookup`: the map's entry under the text at `keyTextID`.
  fileprivate func dataMapLookup(_ outputID: Int, map mapID: Int, keyTextID: Int) {
    u8(NativeSwiftWireOpcode.dataMapLookup).int(outputID).int(mapID).int(keyTextID)
  }
}
