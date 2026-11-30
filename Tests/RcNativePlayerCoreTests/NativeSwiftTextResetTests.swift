import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// `RcPlayerState.beginFrame`'s text rule across writes: every resolution starts from the
/// document's texts with the written ones (`textOverrides`) applied, so a step that reads a text a
/// later step writes sees that start, never the last frame's computed value. The Kotlin twin is
/// `RcValueOrderReferenceTest.aMergeOntoItsOwnOutputAppendsOncePerFrame`.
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

  /// Input: the document alone. Action: three frames. Expected: each frame appends the suffix
  /// once to the document's text, and the earlier reader sees the same start.
  @Test func aMergeOntoItsOwnOutputAppendsOncePerFrame() throws {
    let session = try Self.session()

    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.documentPrefix), "\(frames)")
  }

  /// Input: a host writes the merged text by name. Action: three frames. Expected: each frame
  /// appends once to the host's text, not to the last frame's.
  @Test func aHostTextWriteIsTheStartOfEveryFrame() throws {
    let session = try Self.session()
    _ = try Self.mergedTextsEachFrame(session)

    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.hostPrefix), "\(frames)")
  }

  /// Input: a host write by name, resolved, then cleared. Action: three frames. Expected: each
  /// frame appends once to the document's text again.
  @Test func clearingTheHostTextReturnsEveryFrameToTheDocumentsText() throws {
    let session = try Self.session()
    #expect(session.setString(Self.hostPrefix, for: Self.mergedName))
    _ = try Self.mergedTextsEachFrame(session)

    #expect(session.clearNamedValue(Self.mergedName))
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.documentPrefix), "\(frames)")
  }

  /// Input: a click whose action writes the click source over the merged text. Action: three
  /// frames. Expected: each frame appends once to the written text.
  @Test func aClickTextWriteIsTheStartOfEveryFrame() throws {
    let session = try Self.session()
    _ = try session.snapshot(timeSeconds: 0)

    _ = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    let frames = try Self.mergedTextsEachFrame(session)

    #expect(frames == Self.expectedFrames(prefix: Self.clickSource), "\(frames)")
  }

  /// Input: a copy taken after its source resolved the merge. Action: three frames on the copy.
  /// Expected: the copy resets the texts its source wrote, so each frame appends once; the source
  /// is unaffected.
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
  /// "c" to T5.
  private static func session() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.text(id: suffixID, suffix)
      document.text(id: clickSourceID, clickSource)
      document.text(id: mergedID, documentPrefix)
      document.namedVariable(
        id: mergedID, type: NativeSwiftNamedVariableType.string, name: mergedName)
      document.textMerge(into: readerID, mergedID, suffixID)
      document.textMerge(into: mergedID, mergedID, suffixID)
      document.root { root in
        root.clickableBox { $0.setText(mergedID, toTextAt: clickSourceID) }
      }
    }
  }
}

extension Writer {
  /// `TextMerge`: `outputID` is `firstID` followed by `secondID`.
  fileprivate func textMerge(into outputID: Int, _ firstID: Int, _ secondID: Int) {
    u8(NativeSwiftWireOpcode.textMerge).int(outputID).int(firstID).int(secondID)
  }

  /// `ValueStringChangeAction`: writes the text at `textID` to `targetID`.
  fileprivate func setText(_ targetID: Int, toTextAt textID: Int) {
    u8(NativeSwiftWireOpcode.valueStringChangeAction).int(targetID).int(textID)
  }
}
