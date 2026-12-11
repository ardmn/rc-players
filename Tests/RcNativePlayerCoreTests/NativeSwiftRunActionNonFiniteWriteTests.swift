import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Design rule (d) for actions: a float write whose value is not finite is skipped, and the run's
/// other writes and effects still happen.
@Suite struct NativeSwiftRunActionNonFiniteWriteTests {
  /// The target a non-finite write leaves alone, and another target the same run writes.
  static let skippedTargetID = 920
  static let otherTargetID = 921
  static let divisionByZeroID = 922
  static let soundID = 923
  static let soundBytes = Data([1, 2, 3])
  /// Each target's value before the run, and the finite value the run writes.
  static let valueBeforeTheRun: Float = 4
  static let finiteWrite: Float = 5

  /// How a write gives a value that is not finite.
  enum NonFiniteWrite: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case literalInfinity
    case divisionByZero

    var testDescription: String { rawValue }
  }

  /// Both targets at `valueBeforeTheRun`, `1 / 0`, a sound, and the root `body` writes.
  static func session(_ body: (Writer) -> Void) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.sound(soundID, soundBytes)
      document.floatConstant(skippedTargetID, valueBeforeTheRun)
      document.floatConstant(otherTargetID, valueBeforeTheRun)
      document.floatExpression(divisionByZeroID, [.literal(1), .literal(0), .divide])
      document.root(body)
    }
  }

  /// Writes a value that is not finite, in the form `write`, to `skippedTargetID`.
  static func writeNonFinite(_ actions: Writer, _ write: NonFiniteWrite) {
    switch write {
    case .literalInfinity: actions.setFloat(skippedTargetID, to: .infinity)
    case .divisionByZero: actions.setFloat(skippedTargetID, toExpression: divisionByZeroID)
    }
  }

  /// `other = 5`, then a non-finite write in the form `write`.
  static func writeOtherThenNonFinite(_ actions: Writer, _ write: NonFiniteWrite) {
    actions.setFloat(otherTargetID, to: finiteWrite)
    writeNonFinite(actions, write)
  }

  /// A run action skips its non-finite write, literal or expression alike, and keeps its other one.
  @Test(arguments: NonFiniteWrite.allCases)
  func aRunActionSkipsOnlyItsNonFiniteWrite(_ write: NonFiniteWrite) throws {
    let session = try Self.session { root in
      root.runAction { Self.writeOtherThenNonFinite($0, write) }
    }

    _ = try session.snapshot(timeSeconds: 0)

    let floats = session.currentValues().floats
    #expect(floats[Self.otherTargetID] == Self.finiteWrite)
    #expect(floats[Self.skippedTargetID] == Self.valueBeforeTheRun)
  }

  /// A sound the run plays before its non-finite write is still delivered.
  @Test func aRunActionPlaysItsSoundBesideANonFiniteWrite() throws {
    let session = try Self.session { root in
      root.runAction { actions in
        actions.playSound(Self.soundID)
        Self.writeNonFinite(actions, .divisionByZero)
      }
    }

    _ = try session.snapshot(timeSeconds: 0)

    #expect(session.takeFrameEffects() == [.playSound(id: Self.soundID, data: Self.soundBytes)])
    #expect(session.currentValues().floats[Self.skippedTargetID] == Self.valueBeforeTheRun)
  }

  /// A click skips its non-finite write and keeps its other write, as a run action does.
  @Test func aClickSkipsOnlyItsNonFiniteWrite() throws {
    let session = try Self.session { root in
      root.clickableBox { Self.writeOtherThenNonFinite($0, .divisionByZero) }
    }
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)

    let floats = session.currentValues().floats
    #expect(floats[Self.otherTargetID] == Self.finiteWrite)
    #expect(floats[Self.skippedTargetID] == Self.valueBeforeTheRun)
  }

  // MARK: Texts derived from the run's writes

  static let formattedTextID = 930
  static let copiedTextID = 931
  static let mergedTextID = 932
  static let emptyTextID = 933
  /// How `TextFromFloat` with plain digits shows `finiteWrite`.
  static let finiteWriteText = "5"

  /// `M = text(other)` before `RUN_ACTION { other = 5; copy = text(M); skipped = 1 / 0 }`, and
  /// `M + ""` after it.
  static func formattedWriteSession() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatConstant(otherTargetID, valueBeforeTheRun)
      document.floatConstant(skippedTargetID, valueBeforeTheRun)
      document.floatExpression(divisionByZeroID, [.literal(1), .literal(0), .divide])
      document.text(id: copiedTextID, "")
      document.text(id: emptyTextID, "")
      document.textFromFloat(formattedTextID, .variable(otherTargetID))
      document.root { root in
        root.runAction { actions in
          actions.setFloat(otherTargetID, to: finiteWrite)
          actions.setText(into: copiedTextID, fromTextAt: formattedTextID)
          writeNonFinite(actions, .divisionByZero)
        }
        root.textMerge(into: mergedTextID, formattedTextID, emptyTextID)
      }
    }
  }

  /// The run's kept write shows in the text formatted from it and in a merge of that text.
  @Test func aTextFormattedFromAKeptWriteShowsItBesideANonFiniteWrite() throws {
    let session = try Self.formattedWriteSession()

    _ = try session.snapshot(timeSeconds: 0)

    let values = session.currentValues()
    #expect(values.floats[Self.otherTargetID] == Self.finiteWrite)
    #expect(values.floats[Self.skippedTargetID] == Self.valueBeforeTheRun)
    #expect(values.texts[Self.formattedTextID] == Self.finiteWriteText)
    #expect(values.texts[Self.mergedTextID] == Self.finiteWriteText)
  }
}
