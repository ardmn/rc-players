import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// `.visible(if:)` on a Bool a host wrote as any integer: positive shows the view, zero or
/// negative removes it with its space (AndroidX `IntegerExpressionEvaluator.java:258` at
/// eea249910d72).
@Suite struct VisibleIfBoolSpecTests {
  /// Integers a host may write into a Bool variable: false, the canonical true, the wire value
  /// of INVISIBLE (`Component.java:550` at eea249910d72), and the sign and range extremes.
  static let hostWrittenIntegers = [0, 1, 2, -1, Int(Int32.max), Int(Int32.min)]

  /// How the view under test carries the `.visible(if:)` that reads the host-written variable.
  enum VisibilityModifiers: CaseIterable, Sendable, CustomTestStringConvertible {
    case visibleIf
    case visibleIfInsideAnotherTrueVisibleIf
    case visibleIfOutsideAnotherTrueVisibleIf
    case hiddenThenVisibleIf
    case visibleIfThenHidden

    var testDescription: String {
      switch self {
      case .visibleIf: ".visible(if: flag)"
      case .visibleIfInsideAnotherTrueVisibleIf: ".visible(if: flag).visible(if: other)"
      case .visibleIfOutsideAnotherTrueVisibleIf: ".visible(if: other).visible(if: flag)"
      case .hiddenThenVisibleIf: ".hidden().visible(if: flag)"
      case .visibleIfThenHidden: ".visible(if: flag).hidden()"
      }
    }

    /// Whether the modifiers include `.hidden()`, which SwiftUI keeps as "invisible, keeps its
    /// space" while the view is shown at all.
    var includesHidden: Bool {
      switch self {
      case .hiddenThenVisibleIf, .visibleIfThenHidden: true
      case .visibleIf, .visibleIfInsideAnotherTrueVisibleIf, .visibleIfOutsideAnotherTrueVisibleIf:
        false
      }
    }

    /// The view under test, with `flag` read by `.visible(if:)` and `other` holding true.
    @RemoteViewBuilder
    func view(flag: RemoteBool, other: RemoteBool) -> some RemoteView {
      let box = RemoteColor.red.frame(width: 10, height: 10)
      switch self {
      case .visibleIf: box.visible(if: flag)
      case .visibleIfInsideAnotherTrueVisibleIf: box.visible(if: flag).visible(if: other)
      case .visibleIfOutsideAnotherTrueVisibleIf: box.visible(if: other).visible(if: flag)
      case .hiddenThenVisibleIf: box.hidden().visible(if: flag)
      case .visibleIfThenHidden: box.visible(if: flag).hidden()
      }
    }
  }

  /// A condition derived from the host-written `flag` with `!`, `&&` or `||`.
  enum ConditionsOverFlag: CaseIterable, Sendable, CustomTestStringConvertible {
    case not
    case andTrue
    case orFalse

    var testDescription: String {
      switch self {
      case .not: "!flag"
      case .andTrue: "flag && true"
      case .orFalse: "flag || false"
      }
    }

    func condition(flag: RemoteBool) -> RemoteBool {
      switch self {
      case .not: !flag
      case .andTrue: flag && true
      case .orFalse: flag || false
      }
    }

    /// The condition as Swift evaluates it over `flag`.
    func holds(flagIsTrue: Bool) -> Bool {
      switch self {
      case .not: !flagIsTrue
      case .andTrue: flagIsTrue && true
      case .orFalse: flagIsTrue || false
      }
    }
  }

  /// SwiftUI's `if flag { view }` with `flag` true when the written integer is positive:
  /// removed (gone) when false, else visible, or invisible when `.hidden()` is also applied.
  private func expectedVisibility(written: Int, modifiers: VisibilityModifiers) -> Int {
    // AndroidX's select reads only `> 0` as true:
    // IntegerExpressionEvaluator.java:258 at eea249910d72.
    let flagIsTrue = written > 0
    return switch (flagIsTrue, modifiers.includesHidden) {
    case (false, _): NativeSwiftVisibility.gone
    case (true, true): NativeSwiftVisibility.invisible
    case (true, false): NativeSwiftVisibility.visible
    }
  }

  @Test(arguments: hostWrittenIntegers, VisibilityModifiers.allCases)
  func boolVariableWrittenAsIntegerIsTrueWhenPositive(
    written: Int, modifiers: VisibilityModifiers
  ) throws {
    let flag = RemoteVariable("flag", default: false)
    let other = RemoteVariable("other", default: true)
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteVStack {
        modifiers.view(flag: RemoteBool(flag), other: RemoteBool(other))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    #expect(session.setInteger(written, for: flag.name))

    #expect(
      try visibilityOfTheOnlyView(in: session)
        == expectedVisibility(written: written, modifiers: modifiers))
  }

  @Test(arguments: hostWrittenIntegers, ConditionsOverFlag.allCases)
  func conditionOverBoolWrittenAsIntegerReadsTheFlagAsPositive(
    written: Int, conditionOverFlag: ConditionsOverFlag
  ) throws {
    let flag = RemoteVariable("flag", default: false)
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteVStack {
        RemoteColor.red.frame(width: 10, height: 10)
          .visible(if: conditionOverFlag.condition(flag: RemoteBool(flag)))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    let expected =
      conditionOverFlag.holds(flagIsTrue: written > 0)
      ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone

    #expect(session.setInteger(written, for: flag.name))
    let visibility = try visibilityOfTheOnlyView(in: session)

    withKnownIssue("`!` writes 1 - x, which wraps at Int32.min; tracked separately") {
      #expect(visibility == expected)
    } when: {
      conditionOverFlag == .not && written == Int(Int32.min)
    }
  }
}
