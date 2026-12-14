import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// A text table of `constants` alone, written as a dictionary literal.
extension NativeSwiftTextTable: ExpressibleByDictionaryLiteral {
  public init(dictionaryLiteral constants: (Int, String)...) {
    self.init(constants: Dictionary(uniqueKeysWithValues: constants))
  }
}

/// Every resolution starts from the document's texts with the written ones applied
/// (`RcPlayerState.beginFrame`), whatever wrote them. The unwritten case, Kotlin's
/// `aMergeOntoItsOwnOutputAppendsOncePerFrame`, is in `NativeSwiftTextResolutionTests`.
@Suite struct NativeSwiftTextResetTests {
  /// The text every merge appends.
  private static let suffixID = 3
  private static let suffix = "b"
  /// The text a click writes over the merged text.
  private static let clickSourceID = 4
  private static let clickSource = "c"
  /// The text the document declares, a host may write by name, and a merge appends onto itself.
  private static let mergedID = 5
  private static let documentPrefix = "a"
  private static let mergedName = "USER:label"
  /// A merge of the merged text and the suffix that runs before the merge onto itself.
  private static let readerID = 6
  /// The text a host writes by name.
  private static let hostPrefix = "x"
  /// Enough frames for a text that is not reset to grow visibly.
  private static let frameCount = 3
  /// A counter the root's RUN_ACTION steps once a frame, and its next value.
  private static let counterID = 7
  private static let counterPlusStepID = 8
  private static let counterStep: Float = 1

  /// A text in another Unicode form than its constant stays written, as Kotlin's `String.equals`
  /// tells them apart.
  @Test func aConstantInAnotherUnicodeFormStaysWritten() {
    var table: NativeSwiftTextTable = [Self.mergedID: UnicodeForms.composedEAcute]

    table[Self.mergedID] = UnicodeForms.decomposedEAcute

    #expect(
      Array(table[Self.mergedID]?.utf16 ?? "".utf16) == Array(UnicodeForms.decomposedEAcute.utf16))
  }

  /// After a host writes the merged text by name, each frame appends once to the host's text.
  @Test func aHostTextWriteIsTheStartOfEveryFrame() throws {
    let session = try Self.session()
    _ = try Self.mergedTextsEachFrame(session)

    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.hostPrefix), "\(frames)")
  }

  /// Writing the held host text again moves nothing a frame starts from, though the walk merged
  /// onto it since: a request at the same instant is no new frame (AndroidX keeps the same text).
  @Test func aRewriteOfTheHeldHostTextIsNoNewFrame() throws {
    let session = try Self.session(countingFrames: true)
    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))

    _ = try session.snapshot(timeSeconds: 0)

    #expect(session.currentValues().floats[Self.counterID] == Self.counterStep)
  }

  /// After a host write by name is cleared, each frame appends once to the document's text again.
  @Test func clearingTheHostTextReturnsEveryFrameToTheDocumentsText() throws {
    let session = try Self.session()
    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))
    _ = try Self.mergedTextsEachFrame(session)

    #expect(session.clearNamedValue(Self.mergedName))
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.documentPrefix), "\(frames)")
  }

  /// After a click writes the click source over the merged text, each frame appends once to it.
  @Test func aClickTextWriteIsTheStartOfEveryFrame() throws {
    let session = try Self.session()
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.clickSource), "\(frames)")
  }

  /// A copy taken after its source resolved the merge resets the texts its source wrote, so each
  /// of its frames appends once; the source is unaffected.
  @Test func aDetachedCopyResetsTheTextsItsSourceWrote() throws {
    let session = try Self.session()
    _ = try Self.mergedTextsEachFrame(session)

    let copy = session.detachedCopy()
    let copyFrames = try Self.mergedTextsEachFrame(copy)
    let sourceFrames = try Self.mergedTextsEachFrame(session)

    let expected = Self.expectedFrames(prefix: Self.documentPrefix)
    #expect(copyFrames == expected, "\(copyFrames)")
    #expect(sourceFrames == expected, "\(sourceFrames)")
  }

  /// Per frame, the reader's and the merged text's values: both the frame's start plus the suffix.
  private static func expectedFrames(prefix: String) -> [[String?]] {
    let appendedOnce = prefix + suffix
    return Array(repeating: [appendedOnce, appendedOnce], count: frameCount)
  }

  /// The reader's and the merged text's values after each of `frameCount` frames.
  private static func mergedTextsEachFrame(_ session: NativeSwiftDocumentSession) throws
    -> [[String?]]
  {
    try (0..<frameCount).map { frame in
      let texts = try session.probeValues(timeSeconds: TimeInterval(frame)).texts
      return [texts[readerID], texts[mergedID]]
    }
  }

  /// T6 = T5 + T3, then T5 = T5 + T3, over T5 "a" (named) and T3 "b"; the box's click writes T4
  /// "c" to T5. With `countingFrames`, the root also steps the counter from 0 once a frame.
  private static func session(countingFrames: Bool = false) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.text(id: suffixID, suffix)
      document.text(id: clickSourceID, clickSource)
      document.text(id: mergedID, documentPrefix)
      document.namedVariable(
        id: mergedID, type: NativeSwiftNamedVariableType.string, name: mergedName)
      document.textMerge(into: readerID, mergedID, suffixID)
      document.textMerge(into: mergedID, mergedID, suffixID)
      document.floatConstant(counterID, 0)
      document.floatExpression(
        counterPlusStepID, [.variable(counterID), .literal(counterStep), .add])
      document.root { root in
        if countingFrames {
          root.runAction { $0.setFloat(counterID, toExpression: counterPlusStepID) }
        }
        root.clickableBox { $0.setText(into: mergedID, fromTextAt: clickSourceID) }
      }
    }
  }
}
