import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX text-operation and collection-lookup tests ported to the one-pass session.
@Suite struct NativeSwiftTextResolutionTests {
  /// The text a click's host action is named by, and the name it carries.
  private static let actionNameID = 1
  private static let actionName = "ha"

  @Test func anEditedTextWaitsForEitherOfItsProducersToChange() throws {
    let (textID, inputID, numberID) = (20, 10, 21)
    let name = "source"
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(numberID, 1)
      document.namedVariable(id: numberID, type: NativeSwiftNamedVariableType.float, name: name)
      document.textFromFloat(
        textID, .variable(numberID), flags: NativeSwiftTextFormatter.Flag.fullFormat)
      document.textFromFloat(textID, .literal(2), flags: NativeSwiftTextFormatter.Flag.fullFormat)
      document.root { root in
        root.container({ _ in }) { field in
          field.u8(NativeSwiftWireOpcode.layoutTextInput).int(inputID).int(-1).int(textID)
            .u16(1).u8(NativeSwiftTextInputAttribute.inputFlags.rawValue)
            .int(NativeSwiftTextInputAttribute.Flag.singleLine)
        }
      }
    }

    _ = try session.snapshot()
    #expect(session.textInputValue(componentID: inputID) == "2.0")
    _ = try session.editTextInput("typed", componentID: inputID)
    _ = try session.snapshot(timeSeconds: 1)
    #expect(session.textInputValue(componentID: inputID) == "typed")

    #expect(session.setFloat(3, for: name))
    _ = try session.snapshot(timeSeconds: 2)
    #expect(session.textInputValue(componentID: inputID) == "3.0")
    _ = try session.snapshot(timeSeconds: 3)
    #expect(session.textInputValue(componentID: inputID) == "3.0")
  }

  @Test func editableFloatingLookupsShareSnapshotsAndListenToAllEntries() throws {
    let session = try lookupEditorSession(usesIntegerIndex: false)
    _ = try session.snapshot()
    _ = try session.editTextInput("typed", componentID: 11)

    let writers = try #require(session.editedTextProducerInputs[10])
    let snapshots = writers.values.compactMap(\.lookupEntries)
    try #require(snapshots.count == 2)
    #expect(snapshots[0] === snapshots[1])
    _ = try session.snapshot(timeSeconds: 1)
    #expect(session.textInputValue(componentID: 11) == "typed")

    // AndroidX's array listeners make even an unselected entry dirty the floating lookup.
    #expect(session.setString("updated option", for: "second"))
    _ = try session.snapshot(timeSeconds: 2)
    #expect(session.textInputValue(componentID: 11) == "first")
    let updatedWriters = try #require(session.editedTextProducerInputs[10])
    let updated = updatedWriters.values.compactMap(\.lookupEntries)
    try #require(updated.count == 2)
    #expect(updated[0] === updated[1])
    #expect(updated[0] !== snapshots[0])
  }

  @Test func editableIntegerLookupIgnoresEntryChangesUntilItsIndexMoves() throws {
    let session = try lookupEditorSession(usesIntegerIndex: true)
    _ = try session.snapshot()
    _ = try session.editTextInput("typed", componentID: 11)
    #expect(session.setString("updated option", for: "second"))
    _ = try session.snapshot(timeSeconds: 1)
    #expect(session.textInputValue(componentID: 11) == "typed")

    #expect(session.setInteger(1, for: "index"))
    _ = try session.snapshot(timeSeconds: 2)
    #expect(session.textInputValue(componentID: 11) == "updated option")
  }

  private func lookupEditorSession(usesIntegerIndex: Bool) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.text(id: 12, "first")
      document.text(id: 13, "second")
      document.namedVariable(id: 13, type: NativeSwiftNamedVariableType.string, name: "second")
      document.idList(14, [12, 13])
      if usesIntegerIndex {
        document.integerConstant(15, 0)
        document.namedVariable(id: 15, type: NativeSwiftNamedVariableType.int, name: "index")
        document.textLookupInt(10, list: 14, indexID: 15)
      } else {
        document.textLookup(10, list: 14, index: 0)
        document.textLookup(10, list: 14, index: 0)
      }
      document.root { root in
        root.container({ _ in }) {
          $0.u8(NativeSwiftWireOpcode.layoutTextInput).int(11).int(-1).int(10)
            .u16(1).u8(NativeSwiftTextInputAttribute.inputFlags.rawValue)
            .int(NativeSwiftTextInputAttribute.Flag.singleLine)
        }
      }
    }
  }

  /// `RcPlayerStateTest.anActionSendsTheTextItsOpsComputeFromCurrentValues`: a click after a host
  /// write, with no frame between, sends the text computed from the write: "ticks=50".
  @Test func anActionSendsTheTextComputedFromTheCurrentValues() throws {
    let (tickCountID, prefixID, formattedID, sentTextID) = (2, 3, 4, 5)
    let (initialTicks, writtenTicks): (Float, Float) = (30, 50)
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(tickCountID, initialTicks)
      document.text(id: prefixID, "ticks=")
      document.textFromFloat(formattedID, .variable(tickCountID))
      document.textMerge(into: sentTextID, prefixID, formattedID)
      document.root { root in
        root.clickableBox { $0.sendText(sentTextID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    #expect(session.setFloat(writtenTicks, forID: tickCountID))
    let events = try session.click(
      componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("ticks=\(Int(writtenTicks))"))
    #expect(events == [expected], "\(events)")
  }

  /// `RcPlayerStateTest.aTextNotYetProducedReadsAsEmptyAndAnEmptyPathExpressionDrawsNothing`:
  /// an unproduced text reads as ""; a range past the end selects what there is.
  @Test func aTextNothingProducedReadsAsEmpty() throws {
    let (sourceID, unproducedID) = (1, 99)
    let (mergedID, lengthID, unproducedRangeID, overlongRangeID, lateStartID) = (10, 11, 12, 13, 14)
    let (startPastTheEnd, lengthPastTheEnd, toTheEnd): (Float, Float, Float) = (5, 10, -1)
    let values = try ResolutionTestDocument.dataOnlySession { document in
      document.text(id: sourceID, "abc")
      document.textMerge(into: mergedID, sourceID, unproducedID)
      document.textLength(lengthID, of: unproducedID)
      document.textSubtext(unproducedRangeID, of: unproducedID, start: 0, length: 2)
      document.textSubtext(overlongRangeID, of: sourceID, start: 1, length: lengthPastTheEnd)
      document.textSubtext(lateStartID, of: sourceID, start: startPastTheEnd, length: toTheEnd)
    }.probeValues(timeSeconds: 0)

    #expect(values.texts[mergedID] == "abc", "\(values.texts[mergedID] as Any)")
    #expect(values.floats[lengthID] == 0, "\(values.floats[lengthID] as Any)")
    #expect(values.texts[unproducedRangeID] == "", "\(values.texts[unproducedRangeID] as Any)")
    #expect(values.texts[overlongRangeID] == "bc", "\(values.texts[overlongRangeID] as Any)")
    #expect(values.texts[lateStartID] == "", "\(values.texts[lateStartID] as Any)")
  }

  /// `RcValueOrderReferenceTest.aMergeOntoItsOwnOutputAppendsOncePerFrame` and
  /// `RcPlayerStateTest.anActionLeavesATextAnOpAppendsToAsTheLastFrameLeftIt`: `beginFrame`
  /// resets derived text, so T5 = T5 + T3 draws and sends "ab" every frame.
  @Test func aMergeOntoItsOwnOutputAppendsOncePerFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.selfMergeDocument())
    var drawn: [String?] = []
    var sent: [[NativeSwiftEvent]?] = []

    for time in [0.0, 1.0] {
      drawn += try session.snapshot(timeSeconds: time).drawnTexts
      sent.append(
        try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: time))
    }

    #expect(drawn == ["ab", "ab"], "\(drawn)")
    #expect(sent == [[Self.sentAB], [Self.sentAB]], "\(sent)")
  }

  /// The same Kotlin test as written: an action does not run the merge again, so both send "ab".
  @Test func twoClicksAfterOneFrameSendTheDrawnMerge() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.selfMergeDocument())
    _ = try session.snapshot(timeSeconds: 0)

    let sent = try (0..<2).map { _ in
      try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    }
    #expect(sent == [[Self.sentAB], [Self.sentAB]], "\(sent)")
  }

  /// The event the self-merge document's click sends: T5 after one merge.
  private static let sentAB = NativeSwiftEvent.namedAction(name: actionName, value: .text("ab"))

  /// T5 = T5 + T3 over T5 "a" and T3 "b", drawn at the root; clicking the box sends T5.
  private static func selfMergeDocument() -> Data {
    let (appendedID, mergedID) = (3, 5)
    return ResolutionTestDocument.data { document in
      document.text(id: actionNameID, actionName)
      document.text(id: appendedID, "b")
      document.text(id: mergedID, "a")
      document.textMerge(into: mergedID, mergedID, appendedID)
      document.root { root in
        root.drawText(mergedID)
        root.clickableBox { $0.sendText(mergedID, asActionNamed: actionNameID) }
      }
    }
  }

  /// `RcPlayerStateTest.evaluatesTextOperationsInWireOrder`: T3 = merge, T4 = its tail, F5 = the
  /// tail's length, T6 = T3 upper-cased.
  @Test func textOperationsRunInWireOrder() throws {
    let (headID, tailSourceID, mergedID, tailID, tailLengthID, upperID) = (1, 2, 3, 4, 5, 6)
    let (head, expectedTail) = ("Remote", "Compose")
    let tailStart = Float(head.count + " ".count)
    let toTheEnd: Float = -1
    let values = try ResolutionTestDocument.dataOnlySession { document in
      document.text(id: headID, head)
      document.text(id: tailSourceID, " \(expectedTail)")
      document.textMerge(into: mergedID, headID, tailSourceID)
      document.textSubtext(tailID, of: mergedID, start: tailStart, length: toTheEnd)
      document.textLength(tailLengthID, of: tailID)
      document.textUppercase(upperID, of: mergedID)
    }.probeValues(timeSeconds: 0)

    #expect(values.texts[tailID] == expectedTail, "\(values.texts[tailID] as Any)")
    #expect(
      values.floats[tailLengthID] == Float(expectedTail.count),
      "\(values.floats[tailLengthID] as Any)")
    #expect(values.texts[upperID] == "REMOTE COMPOSE", "\(values.texts[upperID] as Any)")
  }

  /// `RcPlayerStateTest.replaysLayoutContentDataOperationsAfterEveryFrameReset`: a lookup by
  /// I69 = 1 in layout content draws "Morning run" on every frame.
  @Test func aTextLookupByAnIntegerExpressionResolvesEveryFrame() throws {
    let (firstTitleID, secondTitleID, indexID, titleID, contentID) = (66, 67, 69, 70, 2)
    /// The list id the WatchScreenRemote capture uses.
    let titlesListID = 2_097_194
    let session = try ResolutionTestDocument.session { document in
      document.text(id: firstTitleID, "Morning run (0)")
      document.text(id: secondTitleID, "Morning run")
      document.idList(titlesListID, [firstTitleID, secondTitleID])
      document.root { root in
        root.content(componentID: contentID) { content in
          content.integerExpression(indexID, [.literal(1)])
          content.textLookupInt(titleID, list: titlesListID, indexID: indexID)
        }
        root.drawText(titleID)
      }
    }

    for time in [0.0, 1.0] {
      let drawn = try session.snapshot(timeSeconds: time).drawnTexts
      #expect(drawn == ["Morning run"], "t=\(time) \(drawn)")
    }
  }

  /// `RcPlayerStateTest.replaysFloatProducersBeforeTheTextOperationsThatReadThem`: the host writes
  /// F10 = 2; F11 = [10] * 3; T12 formats F11 with one digit: "6".
  @Test func aFloatProducerRunsBeforeTheTextThatFormatsIt() throws {
    let (inputID, productID, formattedID) = (10, 11, 12)
    let factor: Float = 3
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(inputID, 0)
      document.floatExpression(productID, [.variable(inputID), .literal(factor), .multiply])
      document.textFromFloat(
        formattedID, .variable(productID), digits: textDigits(before: 1, after: 0), flags: 0)
      document.drawText(formattedID)
    }

    #expect(session.setFloat(2, forID: inputID))
    let drawn = try session.snapshot(timeSeconds: 0).drawnTexts
    #expect(drawn == ["6"], "\(drawn)")
  }

  /// `RcPlayerStateTest.evaluatesAndroidXCollectionLookupsIntoTypedStores`: TextLookup by a
  /// literal index, TextLookupInt by an integer constant, IdLookup, and a float data-map entry.
  @Test func collectionLookupsFillTheirTypedViews() throws {
    let (zeroID, oneID, keyID, indexID, temperatureID) = (1, 2, 3, 4, 5)
    let (listID, mapID) = (10, 11)
    let (byLiteralID, byIntegerID, byIDLookupID, byMapID) = (20, 21, 22, 23)
    /// `RcPlayerStateTest`'s temperature entry.
    let temperature: Float = 21.5
    let values = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.text(id: zeroID, "zero")
      document.text(id: oneID, "one")
      document.text(id: keyID, "temperature")
      document.integerConstant(indexID, 1)
      document.floatConstant(temperatureID, temperature)
      document.idList(listID, [zeroID, oneID])
      document.floatMap(into: mapID, key: "temperature", valueID: temperatureID)
      document.textLookup(byLiteralID, list: listID, index: 1)
      document.textLookupInt(byIntegerID, list: listID, indexID: indexID)
      document.idLookup(byIDLookupID, list: listID, index: 0)
      document.dataMapLookup(into: byMapID, map: mapID, keyTextID: keyID)
    }.probeValues(timeSeconds: 0)

    #expect(values.texts[byLiteralID] == "one", "\(values.texts[byLiteralID] as Any)")
    #expect(values.texts[byIntegerID] == "one", "\(values.texts[byIntegerID] as Any)")
    #expect(values.integers[byIDLookupID] == zeroID, "\(values.integers[byIDLookupID] as Any)")
    #expect(values.floats[byMapID] == temperature, "\(values.floats[byMapID] as Any)")
  }

  /// AndroidX `RcPlayerDerivedDataTest.textLookupFollowsItsIndex`: a list ["a", "bb", "ccc"], a
  /// named index 0 then 2, T = the entry at the index, F = its length * 10: 10, then 30.
  @Test func aLengthFollowsTheTextALookupPicks() throws {
    let entries = ["a", "bb", "ccc"]
    let entryIDs = [1, 2, 3]
    let (listID, indexID, pickedID, lengthID, scaledID) = (10, 11, 20, 21, 22)
    let (indexName, scale): (String, Float) = ("index", 10)
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      for (entryID, entry) in zip(entryIDs, entries) { document.text(id: entryID, entry) }
      document.idList(listID, entryIDs)
      document.integerConstant(indexID, 0)
      document.namedVariable(id: indexID, type: NativeSwiftNamedVariableType.int, name: indexName)
      document.textLookupInt(pickedID, list: listID, indexID: indexID)
      document.textLength(lengthID, of: pickedID)
      document.floatExpression(scaledID, [.variable(lengthID), .literal(scale), .multiply])
      document.drawRect(widthFrom: scaledID)
    }

    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [Float(entries[0].count) * scale])
    #expect(session.setInteger(2, for: indexName))
    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [Float(entries[2].count) * scale], "\(widths)")
  }
}

extension Writer {
  fileprivate func textLength(_ outputID: Int, of textID: Int) {
    u8(NativeSwiftWireOpcode.textLength).int(outputID).int(textID)
  }

  /// `length` -1 selects to the end.
  fileprivate func textSubtext(_ outputID: Int, of textID: Int, start: Float, length: Float) {
    u8(NativeSwiftWireOpcode.textSubtext).int(outputID).int(textID).float(start).float(length)
  }

  /// The whole of `textID`, upper-cased.
  fileprivate func textUppercase(_ outputID: Int, of textID: Int) {
    let (start, toTheEnd): (Float, Float) = (0, -1)
    u8(NativeSwiftWireOpcode.textTransform).int(outputID).int(textID).float(start).float(toTheEnd)
      .int(NativeSwiftTextTransformOperation.uppercase)
  }

  fileprivate func idList(_ listID: Int, _ entryIDs: [Int]) {
    u8(NativeSwiftWireOpcode.idList).int(listID).int(entryIDs.count)
    for entryID in entryIDs { int(entryID) }
  }

  /// `TextLookup`: the list entry at a literal `index`.
  fileprivate func textLookup(_ outputID: Int, list listID: Int, index: Float) {
    u8(NativeSwiftWireOpcode.textLookup).int(outputID).int(listID).float(index)
  }

  /// `TextLookupInt`: the list entry at the integer `[indexID]`.
  fileprivate func textLookupInt(_ outputID: Int, list listID: Int, indexID: Int) {
    u8(NativeSwiftWireOpcode.textLookupInt).int(outputID).int(listID).int(indexID)
  }

  /// `IdLookup`: the id the list holds at a literal `index`.
  fileprivate func idLookup(_ outputID: Int, list listID: Int, index: Float) {
    u8(NativeSwiftWireOpcode.idLookup).int(outputID).int(listID).float(index)
  }
}
