import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX text-operation and collection-lookup tests ported to the one-pass session.
@Suite struct NativeSwiftTextResolutionTests {
  /// The text a click's host action is named by, and the name it carries.
  private static let actionNameID = 1
  private static let actionName = "ha"
  /// The value a document starts with and the one a host writes before a click, apart so a stale
  /// read shows.
  private static let (initialTicks, writtenTicks) = (30, 50)

  /// `RcPlayerStateTest.anActionSendsTheTextItsOpsComputeFromCurrentValues`: a click after a host
  /// write, with no frame between, sends the text computed from the write: "ticks=50".
  @Test func anActionSendsTheTextComputedFromTheCurrentValues() throws {
    let (tickCountID, prefixID, formattedID, sentTextID) = (2, 3, 4, 5)
    let (initialTicks, writtenTicks) = (Float(Self.initialTicks), Float(Self.writtenTicks))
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

  /// `RcPlayerStateTest.anActionSendsTheTextOfAnExpressionOverAnExpressionFromCurrentValues`: a
  /// host write since the last frame reaches a text formatted through two expressions, "52".
  @Test(arguments: [true, false])
  func anActionSendsTheTextOfAnExpressionOverAnExpressionFromCurrentValues(integerChain: Bool)
    throws
  {
    let (writtenID, innerID, outerID, formattedID) = (2, 3, 4, 5)
    let (initialValue, writtenValue, added) = (Self.initialTicks, Self.writtenTicks, 1)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      if integerChain {
        document.integerConstant(writtenID, initialValue)
        document.namedVariable(
          id: writtenID, type: NativeSwiftNamedVariableType.int, name: writtenName)
        document.integerExpression(innerID, [.variable(writtenID), .literal(added), .add])
        document.integerExpression(outerID, [.variable(innerID), .literal(added), .add])
      } else {
        document.floatConstant(writtenID, Float(initialValue))
        document.namedVariable(
          id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
        document.floatExpression(innerID, [.variable(writtenID), .literal(Float(added)), .add])
        document.floatExpression(outerID, [.variable(innerID), .literal(Float(added)), .add])
      }
      document.textFromFloat(formattedID, .variable(outerID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    let wrote =
      integerChain
      ? session.setInteger(writtenValue, for: writtenName)
      : session.setFloat(Float(writtenValue), for: writtenName)
    #expect(wrote)
    let events = try session.click(
      componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(writtenValue + 2 * added)"))
    #expect(events == [expected], "\(events)")
  }

  /// `RcPlayerStateTest.anActionSendsTheTextOfAnExpressionOverAnExpressionFromCurrentValues`,
  /// "float into integer": an integer expression reads a float expression through its integer view.
  @Test func anActionSendsTheTextOfAnIntegerOverAFloatExpressionFromCurrentValues() throws {
    let (writtenID, innerID, outerID, formattedID) = (2, 3, 4, 5)
    let added = 1
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.floatExpression(innerID, [.variable(writtenID), .literal(Float(added)), .add])
      document.integerExpression(outerID, [.variable(innerID), .literal(added), .add])
      document.textFromFloat(formattedID, .variable(outerID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.writtenTicks + 2 * added)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionLeavesANumberTwoExpressionsDeclareAsTheLastFrameLeftIt`.
  @Test func anActionLeavesANumberTwoExpressionsDeclareAsTheLastFrameLeftIt() throws {
    let (writtenID, declaredID, formattedID) = (2, 3, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      for added: Float in [1, 2] {
        document.floatExpression(declaredID, [.variable(writtenID), .literal(added), .add])
      }
      document.textFromFloat(formattedID, .variable(declaredID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[declaredID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionLeavesANumberAConditionalLoopOrThemeWritesAsTheLastFrameLeftIt`,
  /// its theme case, with a host write so a recomputed value shows.
  @Test func anActionLeavesANumberAThemeWritesAsTheLastFrameLeftIt() throws {
    let (writtenID, themedID, formattedID) = (2, 3, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.light)
      document.floatExpression(themedID, [.variable(writtenID), .literal(1), .add])
      document.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.unspecified)
      document.textFromFloat(formattedID, .variable(themedID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[themedID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerState.EVERY_FRAME_CONTAINERS` leaves out `CanvasOperations`, so it is not replayed.
  @Test func anActionLeavesANumberInCanvasOperationsAsTheLastFrameLeftIt() throws {
    let (writtenID, scopedID, formattedID) = (2, 3, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.textFromFloat(formattedID, .variable(scopedID))
      document.root { root in
        root.canvas(componentID: ResolutionTestDocument.clickBoxID + 1) { canvas in
          canvas.canvasOperations {
            $0.floatExpression(scopedID, [.variable(writtenID), .literal(1), .add])
          }
        }
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[scopedID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerState.EVERY_FRAME_CONTAINERS` leaves out a `FlowLayout`, so it is not replayed.
  @Test func anActionLeavesANumberInAFlowLayoutAsTheLastFrameLeftIt() throws {
    let (writtenID, scopedID, formattedID, flowID) = (2, 3, 5, 40)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.textFromFloat(formattedID, .variable(scopedID))
      document.root { root in
        root.container({
          $0.floatExpression(scopedID, [.variable(writtenID), .literal(1), .add])
        }) {
          $0.u8(NativeSwiftWireOpcode.layoutFlow).int(flowID)
            .int(ResolutionTestDocument.noLayoutAnimation)
            .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
            .int(FloatWord.literal(0).wireWord).int(1).int(1)
        }
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[scopedID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// An id a text op and a number expression both write has no sole writer, as for the Kotlin
  /// player's one `writers` list, so the text keeps the frame's value.
  @Test func anActionLeavesATextANumberExpressionAlsoWritesAsTheLastFrameLeftIt() throws {
    let (writtenID, sharedID) = (2, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.floatExpression(sharedID, [.literal(1)])
      document.textFromFloat(sharedID, .variable(writtenID))
      document.root { root in
        root.clickableBox { $0.sendText(sharedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.initialTicks)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionKeepsAParentsThemeAfterAChildContainerResetsIt`, with a host
  /// write so a recomputed value shows.
  @Test func anActionKeepsAParentsThemeAfterAChildContainerResetsIt() throws {
    let (writtenID, themedID, formattedID, childID) = (2, 3, 5, 101)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.textFromFloat(formattedID, .variable(themedID))
      document.root { root in
        root.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.dark)
        root.content(componentID: childID) {
          $0.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.unspecified)
        }
        root.floatExpression(themedID, [.variable(writtenID), .literal(1), .add])
        root.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.unspecified)
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[themedID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionDoesNotCarryAChildContainersThemeIntoItsParent`.
  @Test func anActionDoesNotCarryAChildContainersThemeIntoItsParent() throws {
    let (writtenID, computedID, formattedID, childID) = (2, 3, 5, 101)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.textFromFloat(formattedID, .variable(computedID))
      document.root { root in
        root.content(componentID: childID) {
          $0.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.dark)
        }
        root.floatExpression(computedID, [.variable(writtenID), .literal(1), .add])
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.writtenTicks + 1)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionDoesNotCarryAConditionalsThemeIntoItsParent`, through a
  /// `CanvasOperations` block: this player refuses a THEME in a conditional body.
  @Test func anActionDoesNotCarryACanvasOperationsThemeIntoItsCanvas() throws {
    let (writtenID, computedID, formattedID, canvasID) = (2, 3, 5, 101)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.textFromFloat(formattedID, .variable(computedID))
      document.root { root in
        root.canvas(componentID: canvasID) { canvas in
          canvas.canvasOperations {
            $0.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.dark)
          }
          canvas.floatExpression(computedID, [.variable(writtenID), .literal(1), .add])
        }
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.writtenTicks + 1)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcActionReplayTest.inputsFirstReadsAnIdOnceHoweverOftenListsNameIt`.
  @Test func inputsFirstReadsAnIdOnceHoweverOftenListsNameIt() {
    // Large enough that reading an id per mention, not per id, shows: 64 x 64 reads.
    let listSize = 64
    let (outerID, innerID) = (0, 1)
    let innerInputs = Array(2..<(2 + listSize))
    var builds: [Int: Int] = [:]

    let order = NativeSwiftActionReplay.inputsFirst(outerID) { id -> (node: Int, reads: [Int])? in
      builds[id, default: 0] += 1
      switch id {
      case outerID: return (id, Array(repeating: innerID, count: listSize))
      case innerID: return (id, innerInputs)
      default: return nil
      }
    }

    #expect(order.map(\.id) == [innerID, outerID])
    #expect(builds[innerID] == 1)
  }

  /// An alias after a THEME is scoped as any number the theme writes, so it reads as last drawn.
  @Test func anActionLeavesAnAliasAThemeWritesAsTheLastFrameLeftIt() throws {
    let (writtenID, aliasID, formattedID) = (2, 3, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.light)
      document.u8(NativeSwiftWireOpcode.dataFloat).int(aliasID)
        .int(FloatWord.variable(writtenID).wireWord)
      document.u8(NativeSwiftWireOpcode.theme).int(NativeSwiftTheme.unspecified)
      document.textFromFloat(formattedID, .variable(aliasID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[aliasID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// A DATA_FLOAT naming another id does not stop expressions over it recomputing. The Kotlin
  /// player keeps such a word as raw NaN bits, so it has no counterpart.
  @Test func anActionSendsTheTextOfAnExpressionOverAnAliasFromCurrentValues() throws {
    let (baseID, aliasID, writtenID, computedID, formattedID) = (2, 3, 4, 6, 5)
    let writtenName = "written"
    /// Apart from the ticks, so a sum that skipped the alias shows.
    let baseValue: Float = 7
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(baseID, baseValue)
      document.u8(NativeSwiftWireOpcode.dataFloat).int(aliasID).int(
        FloatWord.variable(baseID).wireWord)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.floatExpression(computedID, [.variable(writtenID), .variable(aliasID), .add])
      document.textFromFloat(formattedID, .variable(computedID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.writtenTicks + Int(baseValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionLeavesNumbersInACycleAsTheLastFrameLeftThem`.
  @Test func anActionLeavesNumbersInACycleAsTheLastFrameLeftThem() throws {
    let (firstID, secondID, writtenID, formattedID) = (2, 3, 4, 5)
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      for valueID in [firstID, secondID, writtenID] {
        document.floatConstant(valueID, Float(Self.initialTicks))
      }
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      document.floatExpression(firstID, [.variable(secondID), .literal(1), .add])
      document.floatExpression(secondID, [.variable(firstID), .literal(1), .add])
      document.textFromFloat(formattedID, .variable(firstID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let drawnValue = try #require(session.floats[firstID])
    #expect(session.setFloat(Float(Self.writtenTicks), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Int(drawnValue))"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionSendsTheValueItWroteOverAnExpression`.
  @Test func anActionSendsTheValueItWroteOverAnExpression() throws {
    let (writtenID, computedID, formattedID) = (2, 3, 5)
    /// Apart from the expression's own value, so a recomputed copy shows.
    let overrideValue = 70
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.floatExpression(computedID, [.variable(writtenID), .literal(1), .add])
      document.textFromFloat(formattedID, .variable(computedID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.overrideFloat(computedID, Float(overrideValue)))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(overrideValue)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionSendsTheTextOfALongExpressionChainFromCurrentValues`, at a length
  /// the decoder's expression-word budget admits: the action computes the chain without recursion.
  @Test func anActionSendsTheTextOfALongExpressionChainFromCurrentValues() throws {
    let (writtenID, formattedID, chainStartID) = (2, 5, 100)
    /// Three words an expression, under `maximumDecodedExpressionWords`.
    let chainLength = 50_000
    let writtenValue = Self.writtenTicks
    let writtenName = "written"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.namedVariable(
        id: writtenID, type: NativeSwiftNamedVariableType.float, name: writtenName)
      for position in 0..<chainLength {
        let inputID = position == 0 ? writtenID : chainStartID + position - 1
        document.floatExpression(chainStartID + position, [.variable(inputID), .literal(1), .add])
      }
      document.textFromFloat(formattedID, .variable(chainStartID + chainLength - 1))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(Float(writtenValue), for: writtenName))

    let events = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(writtenValue + chainLength)"))
    #expect(events == [expected], "\(events as Any)")
  }

  /// `RcPlayerStateTest.anActionLeavesANumberAnExpressionAccumulatesAsTheLastFrameLeftIt`: x = x + 1
  /// reads its own output, so two clicks after one frame both send the frame's "21".
  @Test func anActionLeavesANumberAnExpressionAccumulatesAsTheLastFrameLeftIt() throws {
    let (accumulatedID, formattedID) = (2, 5)
    let added: Float = 1
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(accumulatedID, Float(Self.initialTicks))
      document.floatExpression(
        accumulatedID, [.variable(accumulatedID), .literal(added), .add])
      document.textFromFloat(formattedID, .variable(accumulatedID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    var sent: [NativeSwiftEvent] = []
    for _ in 0..<2 {
      sent +=
        try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0) ?? []
    }

    let drawn = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.initialTicks + Int(added))"))
    #expect(sent == [drawn, drawn], "\(sent)")
  }

  /// `RcPlayerStateTest.anActionLeavesANumberAConditionalOrLoopWritesAsTheLastFrameLeftIt`: an
  /// expression in a branch that did not run is not run for a click, which sends "30".
  @Test func anActionLeavesANumberAConditionalWritesAsTheLastFrameLeftIt() throws {
    let (writtenID, formattedID) = (2, 5)
    let branchValue: Float = 80
    let documentBytes = ResolutionTestDocument.data { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.floatConstant(writtenID, Float(Self.initialTicks))
      document.conditional(NativeSwiftConditionalType.equal, .literal(0), .literal(1)) {
        $0.floatExpression(writtenID, [.literal(branchValue)])
      }
      document.textFromFloat(formattedID, .variable(writtenID))
      document.root { root in
        root.clickableBox { $0.sendText(formattedID, asActionNamed: Self.actionNameID) }
      }
    }
    let sent = Result {
      let session = try NativeSwiftDocumentSession.open(data: documentBytes)
      _ = try session.snapshot(timeSeconds: 0)
      return try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    }

    let drawn = NativeSwiftEvent.namedAction(
      name: Self.actionName, value: .text("\(Self.initialTicks)"))
    try withKnownIssue("an expression inside a conditional body refuses the document") {
      let events = try sent.get()
      #expect(events == [drawn], "\(events as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "not yet structurally migrated")
    }
  }

  /// `RcPlayerStateTest.anActionSendsTheTextALookupPicksByAnIndexTheHostChangedSinceTheFrame`: a
  /// `select`'s index is its own expression over the condition, which the host turned off.
  @Test func anActionSendsTheTextALookupPicksByAnIndexTheHostChangedSinceTheFrame() throws {
    let (conditionID, indexID, offID, onID, listID, pickedID) = (2, 3, 10, 11, 12, 5)
    let conditionName = "condition"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.integerConstant(conditionID, 1)
      document.namedVariable(
        id: conditionID, type: NativeSwiftNamedVariableType.int, name: conditionName)
      document.integerExpression(indexID, [.variable(conditionID)])
      document.text(id: offID, "Off")
      document.text(id: onID, "On")
      document.idList(listID, [offID, onID])
      document.textLookup(pickedID, list: listID, index: .variable(indexID))
      document.root { root in
        root.clickableBox { $0.sendText(pickedID, asActionNamed: Self.actionNameID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setInteger(0, for: conditionName))

    let sent = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let expected = NativeSwiftEvent.namedAction(name: Self.actionName, value: .text("Off"))
    #expect(sent == [expected], "\(sent as Any)")
    // The copy computed the index aside; the session keeps the frame's until the next frame.
    #expect(session.integers[indexID] == 1)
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

  /// `TextLookup`: the list entry at the float `index`, a literal or a value by id.
  fileprivate func textLookup(_ outputID: Int, list listID: Int, index: FloatWord) {
    u8(NativeSwiftWireOpcode.textLookup).int(outputID).int(listID).int(index.wireWord)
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
