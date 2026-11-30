import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX loop and conditional tests ported to the one-pass session.
@Suite struct NativeSwiftLoopConditionalResolutionTests {
  private typealias Condition = NativeSwiftConditionalType

  /// The box a conditional lays out when it holds.
  private static let branchBoxID = 5
  /// What `RcPlayerStateTest`'s conditionals compare against, and the value below it.
  private static let comparedTo: Float = 3
  private static let below: Float = 2

  /// A document whose root holds a conditional over `left` and `right` laying out the branch box.
  private static func conditionalDocument(_ type: Int, _ left: FloatWord, _ right: FloatWord)
    -> Data
  {
    ResolutionTestDocument.data { document in
      document.root { root in
        root.conditional(type, left, right) { $0.box(componentID: branchBoxID) }
      }
    }
  }

  /// `RcPlayerStateTest.loopRefreshesHoistedExpressionsThatReadItsIndex`: F45 = [42] * 40 is
  /// evaluated again on each pass of a loop over index 42: 0, 40, 80.
  @Test func aLoopRefreshesTheExpressionsThatReadItsIndex() throws {
    let (indexID, indexCopyID, scaledID, offsetID) = (42, 43, 44, 45)
    let (firstFactor, secondFactor): (Float, Float) = (20, 2)
    let passes = 3
    let documentBytes = ResolutionTestDocument.data { document in
      document.floatExpression(indexCopyID, [.variable(indexID)])
      document.floatExpression(
        scaledID, [.variable(indexCopyID), .literal(firstFactor), .multiply])
      document.floatExpression(offsetID, [.variable(scaledID), .literal(secondFactor), .multiply])
      document.loop(indexID: indexID, from: 0, until: Float(passes)) { body in
        body.drawRect(leftFrom: offsetID)
      }
    }

    let leftEdges = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot()
      .drawnLeftEdges
    let expected = (0..<passes).map { Float($0) * firstFactor * secondFactor }
    withKnownIssue("an expression outside a loop is not evaluated again for each pass") {
      #expect(leftEdges == expected, "Kotlin \(expected); Swift \(leftEdges)")
    }
  }

  /// `RcPlayerStateTest.evaluatesEveryAndroidXConditionalTypeIncludingChangedState`, literal
  /// half: 2 and 3 against 3 for each type; the branch is drawn when it holds.
  @Test(arguments: [
    (Condition.equal, below, false), (Condition.equal, comparedTo, true),
    (Condition.notEqual, below, true), (Condition.notEqual, comparedTo, false),
    (Condition.lessThan, below, true), (Condition.lessThan, comparedTo, false),
    (Condition.lessThanOrEqual, below, true), (Condition.lessThanOrEqual, comparedTo, true),
    (Condition.greaterThan, below, false), (Condition.greaterThan, comparedTo, false),
    (Condition.greaterThanOrEqual, below, false), (Condition.greaterThanOrEqual, comparedTo, true),
  ])
  func eachConditionalTypeComparesAsKotlinDoes(type: Int, left: Float, holds: Bool) throws {
    let documentBytes = Self.conditionalDocument(type, .literal(left), .literal(Self.comparedTo))

    let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root
    let branchDrawn = root.node(withComponentID: Self.branchBoxID) != nil
    #expect(branchDrawn == holds, "type \(type), \(left) vs \(Self.comparedTo)")
  }

  /// The same Kotlin test: an unknown type (`condition(99)`) is false.
  @Test func anUnknownConditionalTypeDoesNotHold() throws {
    let unknownType = 99
    let documentBytes = Self.conditionalDocument(
      unknownType, .literal(Self.below), .literal(Self.comparedTo))

    let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root
    #expect(root.node(withComponentID: Self.branchBoxID) == nil)
  }

  /// `RcValueOrderReferenceTest`: `[50] == 2` over F50 = 1 + 1 holds once the expression has run.
  @Test func aConditionalReadsAComputedFloat() throws {
    let sumID = 50
    let documentBytes = ResolutionTestDocument.data { document in
      document.floatExpression(sumID, [.literal(1), .literal(1), .add])
      document.root { root in
        root.conditional(Condition.equal, .variable(sumID), .literal(2)) {
          $0.box(componentID: Self.branchBoxID)
        }
      }
    }

    let result = Result { try NativeSwiftDocumentSession.open(data: documentBytes).snapshot() }
    withKnownIssue("a conditional is decided at decode, before any expression has run") {
      let root = try result.get().root
      #expect(root.node(withComponentID: Self.branchBoxID) != nil, "Kotlin draws the branch")
    }
  }

  /// AndroidX `RcPlayerImperativeExpressionTest.loopAccumulator_readsTheValueAfterTheLoop`:
  /// F70 = 0, then a four-pass loop writing F70 = [70] + 20; a rect after the loop is 80 wide.
  @Test func aLoopAccumulatorReadsTheValueAfterTheLoop() throws {
    let (accumulatorID, unreadIndexID) = (70, 0)
    let (passes, increment): (Float, Float) = (4, 20)
    let documentBytes = ResolutionTestDocument.data { document in
      document.floatConstant(accumulatorID, 0)
      document.loop(indexID: unreadIndexID, from: 0, until: passes) { body in
        body.floatExpression(accumulatorID, [.variable(accumulatorID), .literal(increment), .add])
      }
      document.drawRect(widthFrom: accumulatorID)
    }

    let result = Result { try NativeSwiftDocumentSession.open(data: documentBytes).snapshot() }
    try withKnownIssue("a float expression inside a loop body is refused at decode") {
      let widths = try result.get().drawnWidths
      #expect(widths == [passes * increment], "\(widths)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "not yet structurally migrated")
    }
  }
}
