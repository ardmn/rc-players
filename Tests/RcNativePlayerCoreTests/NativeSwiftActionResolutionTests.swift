import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX tests of document actions, events and the overrides they leave, ported to
/// the one-pass session.
@Suite struct NativeSwiftActionResolutionTests {
  private typealias System = NativeSwiftSystemVariables

  private static let clickBoxID = ResolutionTestDocument.clickBoxID
  /// What a run action writes in the run-action tests.
  private static let runActionWrite = 4

  /// `RcPlayerStateTest.runActionExecutesInWireOrderWithoutSchedulingClickInvalidation`, value
  /// half: a run action's write is visible to its frame.
  @Test func aRunActionsWriteIsVisibleInItsFrame() throws {
    let targetID = 20
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(targetID, 0)
      document.root { root in
        root.runAction { $0.setInteger(targetID, to: Self.runActionWrite) }
        root.drawRect(widthFrom: targetID)
      }
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [Float(Self.runActionWrite)], "\(widths)")
  }

  /// A `RUN_ACTION`'s write re-runs the steps (`reapplyResolutionSteps`), so a value declared
  /// before it draws the write in that frame.
  @Test func aValueDerivedFromARunActionsWriteDrawsInItsFrame() throws {
    let (targetID, doubledID) = (20, 21)
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(targetID, 0)
      document.floatExpression(doubledID, [.variable(targetID), .literal(2), .multiply])
      document.root { root in
        root.runAction { $0.setInteger(targetID, to: Self.runActionWrite) }
        root.drawRect(widthFrom: doubledID)
      }
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [Float(Self.runActionWrite) * 2], "\(widths)")
  }

  /// `RunActionOperation.java:100-103` runs only `ActionOperation`s, and `PlaySound` is none.
  @Test func aRunActionKeepsItsWriteAndNoSound() throws {
    let targetID = System.firstDocumentID
    let soundID = System.firstDocumentID + 1
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(targetID, 0)
      document.root { root in
        root.runAction {
          $0.u8(NativeSwiftWireOpcode.playSound).int(soundID)
          $0.setInteger(targetID, to: Self.runActionWrite)
        }
      }
    }

    _ = try session.snapshot(timeSeconds: 0)

    #expect(session.document.runActions.map(\.actions.count) == [1])
    #expect(session.currentValues().integers[targetID] == Self.runActionWrite)
  }

  /// AndroidX `ValueFloatExpressionChangeActionOperationTest`: [target] + 2.5 from 4, two clicks
  /// give 9.
  @Test func aFloatExpressionActionReadsTheValueTheLastClickWrote() throws {
    let (targetID, nextID) = (50, 51)
    let (start, step): (Float, Float) = (4, 2.5)
    let clicks = 2
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, start)
      document.floatExpression(nextID, [.variable(targetID), .literal(step), .add])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: nextID) }
        root.drawRect(widthFrom: targetID)
      }
    }

    for _ in 0..<clicks {
      _ = try session.snapshot(timeSeconds: 0)
      _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [start + Float(clicks) * step], "\(widths)")
  }

  /// AndroidX `ValueIntegerExpressionChangeActionOperationTest.testIncrementMultipleTimes`:
  /// I42 = 0, expression [42] + 1, three clicks give 1, 2, 3.
  @Test func anIntegerExpressionActionIncrementsOnEachClick() throws {
    let (counterID, incrementID) = (42, 60)
    let clicks = 3
    let session = try ResolutionTestDocument.session { document in
      document.integerConstant(counterID, 0)
      document.integerExpression(incrementID, [.variable(counterID), .literal(1), .add])
      document.root { root in
        root.clickableBox { $0.setInteger(counterID, toExpression: incrementID) }
        root.drawRect(widthFrom: counterID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    var countsAfterEachClick: [Float] = []
    for _ in 0..<clicks {
      _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
      countsAfterEachClick += try session.snapshot(timeSeconds: 0).drawnWidths
    }
    #expect(countsAfterEachClick == (1...clicks).map(Float.init), "\(countsAfterEachClick)")
  }

  /// `RcPlayerState.setHostDensity` publishes at once, so a click before the next frame reads it.
  @Test func aHostDensityIsReadByInputBeforeTheNextFrame() throws {
    let (targetID, scaledDensityID) = (50, 51)
    let (scale, hostDensity): (Float, Float) = (10, 3)
    let session = try ResolutionTestDocument.session { document in
      document.floatExpression(
        scaledDensityID, [.variable(System.density), .literal(scale), .multiply])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: scaledDensityID) }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    session.setHostDensity(hostDensity)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    #expect(session.currentValues().floats[targetID] == hostDensity * scale)
  }

  /// Kotlin's `floatExpressions` map holds the last expression declared at an id.
  @Test func aFloatExpressionActionEvaluatesTheLastExpressionAtItsID() throws {
    let (targetID, expressionID) = (50, 51)
    let (shadowed, last): (Float, Float) = (3, 9)
    let session = try ResolutionTestDocument.session { document in
      document.floatExpression(expressionID, [.literal(shadowed)])
      document.floatExpression(expressionID, [.literal(last)])
      document.root { root in
        root.clickableBox { $0.setFloat(targetID, toExpression: expressionID) }
      }
    }

    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)
    #expect(session.currentValues().floats[targetID] == last)
  }

  /// Clearing the named float returns ownership to its expression.
  @Test func aClearGivesTheExpressionBackItsValueAfterAnAction() throws {
    let targetName = "v"
    let session = try NativeSwiftDocumentSession.open(
      data: Self.overriddenExpressionDocument(named: targetName))
    _ = try session.snapshot(timeSeconds: 0)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)

    #expect(session.clearNamedValue(targetName))
    let afterClear = try [0.0, 1.0].map {
      try session.probeValues(timeSeconds: $0).floats[Self.overriddenID]
    }
    #expect(afterClear == [Self.expressionValue, Self.expressionValue])
  }

  /// A detached copy keeps a document action's override over its expression.
  @Test func anActionOverrideSurvivesADetachedCopy() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.overriddenExpressionDocument(named: nil))
    #expect(
      try session.probeValues(timeSeconds: 0).floats[Self.overriddenID] == Self.expressionValue)
    _ = try session.click(componentID: Self.clickBoxID, timeSeconds: 0)

    let copy = session.detachedCopy()
    #expect(try copy.probeValues(timeSeconds: 1).floats[Self.overriddenID] == Self.clickWrite)
    #expect(try session.probeValues(timeSeconds: 1).floats[Self.overriddenID] == Self.clickWrite)
  }

  /// The float expression the override tests replace, what it evaluates to, and what a click
  /// writes over it.
  private static let overriddenID = 50
  private static let expressionValue: Float = 3
  private static let clickWrite: Float = 7

  /// F50 = 3 as an expression, optionally named `name`; clicking the box writes 7 to it.
  private static func overriddenExpressionDocument(named name: String?) -> Data {
    ResolutionTestDocument.data { document in
      document.floatExpression(overriddenID, [.literal(expressionValue)])
      if let name {
        document.namedVariable(
          id: overriddenID, type: NativeSwiftNamedVariableType.float, name: name)
      }
      document.root { root in
        root.clickableBox { $0.setFloat(overriddenID, to: clickWrite) }
      }
    }
  }

  // MARK: - Events

  /// The event the event tests dispatch, by type and filter metadata; any pair the handler names.
  private static let (eventType, eventFilter) = (5, 7)
  /// The flag the handler reports when it runs.
  private static let handlerFlag = 1
  /// Where the handler writes the event's data, and the integer its action sets to 1.
  private static let (eventDataID, handledMarkerID) = (40, 60)

  /// A document with event data F40, the operations `expressions` writes, and a handler for the
  /// event that writes its data to F40 and, when `condition` holds, sets I60 to 1.
  private static func eventDocument(expressions: (Writer) -> Void, condition: [FloatWord]) -> Data {
    ResolutionTestDocument.data { document in
      document.floatConstant(eventDataID, 0)
      expressions(document)
      document.eventHandler(
        type: eventType, filter: eventFilter, flags: handlerFlag, dataIDs: [eventDataID],
        condition: condition
      ) { $0.setInteger(handledMarkerID, to: 1) }
      document.root { _ in }
    }
  }

  /// An event's data re-runs the steps before its condition (`reapplyResolutionSteps`):
  /// max([40] * 2 - 5, 0) for data 3 is not zero, so the handler runs.
  @Test func anEventConditionReadsAValueDerivedFromItsData() throws {
    let doubledID = 41
    let (subtrahend, eventData): (Float, Float) = (5, 3)
    let documentBytes = Self.eventDocument(
      expressions: { document in
        document.floatExpression(doubledID, [.variable(Self.eventDataID), .literal(2), .multiply])
      },
      condition: [.variable(doubledID), .literal(subtrahend), .subtract, .literal(0), .maximum])
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)
    _ = try session.snapshot(timeSeconds: 0)

    let dispatch = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [eventData], timeSeconds: 0)
    #expect(dispatch.handledFlags == [Self.handlerFlag], "\(dispatch.handledFlags)")
    #expect(session.currentValues().integers[Self.handledMarkerID] == 1)
  }

  /// `RcPlayerState`'s init ends with `beginFrame()`, so an event before any frame reads the
  /// loaded density 1: 14 / [DENSITY] is 14, not a refused 14 / 0.
  @Test func anEventBeforeTheFirstFrameReadsTheLoadedDensity() throws {
    let quotientID = 50
    let (numerator, eventData): (Float, Float) = (14, 3)
    let documentBytes = Self.eventDocument(
      expressions: { document in
        document.floatExpression(
          quotientID, [.literal(numerator), .variable(System.density), .divide])
      },
      condition: [.literal(1)])
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)

    let dispatch = try session.dispatchEvent(
      type: Self.eventType, metadata: Self.eventFilter, data: [eventData], timeSeconds: 0)
    #expect(dispatch.handledFlags == [Self.handlerFlag], "\(dispatch.handledFlags)")
    #expect(session.currentValues().floats[quotientID] == numerator)
  }
}

extension Writer {
  /// An `EventAction` handler, as `EventActionOperation.read` reads it: its actions run when the
  /// event `type` with metadata `filter` arrives and `condition` holds.
  fileprivate func eventHandler(
    type: Int, filter: Int, flags: Int, dataIDs: [Int], condition: [FloatWord],
    _ actions: (Writer) -> Void
  ) {
    container(actions) { header in
      header.u8(NativeSwiftWireOpcode.eventAction).int(NativeSwiftEventActionWire.version)
        .int(type).int(filter).u16(NativeSwiftEventActionWire.flagNone).u16(flags)
      header.int(dataIDs.count)
      for dataID in dataIDs { header.int(dataID) }
      header.int(condition.count)
      for expressionToken in condition { header.int(expressionToken.wireWord) }
    }
  }
}
