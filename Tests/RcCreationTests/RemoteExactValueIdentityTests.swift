import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// Distinct encoded values stay distinct: 1 / +0.0 and 1 / -0.0 are +/-infinity (IEEE 754); texts
/// are equal by exact UTF-8 bytes, which for valid strings match the UTF-16 units Java compares
/// (`RemoteComposeWriter.java:3127-3133` at be1fd5a015b8).
@Suite struct RemoteExactValueIdentityTests {
  /// "é" as one code point (NFC) and as "e" plus a combining acute accent (NFD). Swift `String`
  /// equality treats them as equal, so every check below compares UTF-8 bytes.
  private static let composedAccent = "\u{E9}"
  private static let decomposedAccent = "e\u{301}"
  private static let composedAccentBytes: [UInt8] = [0xC3, 0xA9]
  private static let decomposedAccentBytes: [UInt8] = [0x65, 0xCC, 0x81]

  /// The host float read by the divisions, and the clamp that turns each infinity into a number
  /// the text can show: +inf clamps to the upper bound, -inf to the lower one.
  private static let hostFloatName = "x"
  private static let hostPositive = 1.0
  private static let hostNegative = -1.0
  private static let clampRange = hostNegative...hostPositive
  private static let clampedPositive = "1"
  private static let clampedNegative = "-1"

  private static let documentWidth = 200.0
  private static let documentHeight = 100.0
  private static let hostTextName = "name"
  private static let hostTextDefault = "n"
  private static let labelName = "label"
  private static let firstTapLabel = "a"
  private static let sharedSuffix = "a"
  private static let secondTapLabel = "b"

  /// Two quiet NaNs whose payloads differ (lowest bits 01 and 10).
  private static let nanPayloadBits: UInt32 = 0x7FC0_0001
  private static let otherNanPayloadBits: UInt32 = 0x7FC0_0002

  /// Far under the 1 MB text, over what hashing and the allocator's own bookkeeping may take.
  private static let copyBudgetBytes = bytesPerKilobyte * budgetKilobytes
  private static let budgetKilobytes = 64
  private static let bytesPerKilobyte = 1_024
  private static let megabyte = bytesPerKilobyte * bytesPerKilobyte

  /// Same length and first byte, different last byte.
  private static let textEndingInA = "xa"
  private static let textEndingInB = "xb"
  private static let nonAsciiText = "caf\u{E9} \u{1F600}"

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  private func shownBytes(_ session: NativeSwiftDocumentSession) throws -> [[UInt8]] {
    try session.allNodeTexts().map { Array($0.utf8) }
  }

  private func operations(_ document: RemoteDocument) throws -> [WireOperation] {
    try WireDocument.load(from: document.encode()).operations
  }

  private func textDataBytes(_ operations: [WireOperation]) -> [[UInt8]] {
    operations.compactMap {
      if case .textData(let text) = $0 { Array(text.text.utf8) } else { nil }
    }
  }

  private func textBytesByID(_ operations: [WireOperation]) -> [Int32: [UInt8]] {
    var bytes: [Int32: [UInt8]] = [:]
    for case .textData(let text) in operations { bytes[text.textId] = Array(text.text.utf8) }
    return bytes
  }

  /// Shows the host float divided by `positiveZero`, then by `negativeZero`, each clamped to the range.
  private func infinitiesDocument(
    positiveZero: RemoteFloat, negativeZero: RemoteFloat
  ) -> RemoteDocument {
    let host = RemoteFloat(RemoteVariable(Self.hostFloatName, default: Self.hostPositive))
    return RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("\((host / positiveZero).clamped(to: Self.clampRange), decimals: 0)")
        RemoteText("\((host / negativeZero).clamped(to: Self.clampRange), decimals: 0)")
      }
    }
  }

  @Test func oneDividedByPositiveAndNegativeZeroAreOppositeInfinities() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: RemoteFloat(-0.0))
    let session = try open(document)

    #expect(try session.allNodeTexts() == [Self.clampedPositive, Self.clampedNegative])
    #expect(session.setFloat(Float(Self.hostNegative), for: Self.hostFloatName))
    #expect(try session.allNodeTexts() == [Self.clampedNegative, Self.clampedPositive])
  }

  @Test func theNegatedZeroConstantDividesAsMinusZero() throws {
    let document = infinitiesDocument(
      positiveZero: RemoteFloat(0.0), negativeZero: -RemoteFloat(0.0))

    #expect(try open(document).allNodeTexts() == [Self.clampedPositive, Self.clampedNegative])
  }

  @Test func canonicallyEqualTextsWithDifferentBytesAreTwoTextsEachPlayedAsWritten() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.composedAccent)
        RemoteText(Self.decomposedAccent)
      }
    }

    let declared = try textDataBytes(operations(document))
    #expect(declared.filter { $0 == Self.composedAccentBytes }.count == 1)
    #expect(declared.filter { $0 == Self.decomposedAccentBytes }.count == 1)
    #expect(
      try shownBytes(open(document)) == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  @Test func floatsWithZeroOfEitherSignAreDifferentSetMembers() {
    let positiveZero = RemoteFloat(0.0)
    let negativeZero = RemoteFloat(-0.0)

    #expect(positiveZero != negativeZero)
    #expect(Set([positiveZero, negativeZero]).count == 2)
  }

  @Test func textsWithCanonicallyEqualButDifferentBytesAreDifferentSetMembers() {
    let composed = RemoteString(Self.composedAccent)
    let decomposed = RemoteString(Self.decomposedAccent)

    #expect(composed != decomposed)
    #expect(Set([composed, decomposed]).count == 2)
  }

  @Test func textsWithTheSameLengthAndFirstByteButADifferentLaterByteAreDifferent() {
    let endingInA = ByteExactText(Self.textEndingInA)
    let endingInB = ByteExactText(Self.textEndingInB)

    #expect(endingInA != endingInB)
    #expect(Set([endingInA, endingInB]).count == 2)
  }

  @Test func setTextActionsWithDifferentBytesWriteTwoTextsEachWrittenAsGiven() throws {
    let label = RemoteVariable(Self.labelName, default: Self.hostTextDefault)
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.firstTapLabel).onTapGesture(.set(label, to: Self.composedAccent))
        RemoteText(Self.secondTapLabel).onTapGesture(.set(label, to: Self.decomposedAccent))
      }
    }

    let operations = try operations(document)
    let texts = textBytesByID(operations)
    let written = operations.compactMap {
      if case .valueStringChangeActionOperation(let action) = $0 {
        texts[action.valueId]
      } else {
        nil
      }
    }

    #expect(written == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  @Test func hostActionsNamedWithDifferentBytesWriteTwoNamesEachWrittenAsGiven() throws {
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(Self.firstTapLabel).onTapGesture(.host(Self.composedAccent))
        RemoteText(Self.secondTapLabel).onTapGesture(.host(Self.decomposedAccent))
      }
    }

    let operations = try operations(document)
    let texts = textBytesByID(operations)
    let names = operations.compactMap {
      if case .hostNamedAction(let action) = $0 { texts[action.textId] } else { nil }
    }

    #expect(names == [Self.composedAccentBytes, Self.decomposedAccentBytes])
  }

  #if canImport(Darwin)
    /// One at a time: the recorder owns the process-wide `malloc_logger` hook.
    @Suite(.serialized) struct AllocationTests {
      @Test func hashingAMegabyteTextAllocatesNoCopyOfIt() throws {
        let megabyteText = ByteExactText(
          String(repeating: "a", count: RemoteExactValueIdentityTests.megabyte))
        var hasher = Hasher()

        let largestAllocation = try AllocationRecorder.largestAllocation {
          megabyteText.hash(into: &hasher)
          _ = hasher.finalize()
        }

        #expect(largestAllocation < RemoteExactValueIdentityTests.copyBudgetBytes)
      }

      @Test func theAllocationRecorderSeesAnAllocationOverTheBudget() throws {
        let largestAllocation = try AllocationRecorder.largestAllocation {
          let block = UnsafeMutableRawPointer.allocate(
            byteCount: RemoteExactValueIdentityTests.copyBudgetBytes * 2, alignment: 1)
          block.deallocate()
        }

        #expect(largestAllocation >= RemoteExactValueIdentityTests.copyBudgetBytes)
      }
    }
  #endif

  #if canImport(ObjectiveC)
    /// A bridged `NSString` is not contiguous UTF-8, so its hash takes the byte-by-byte path.
    @Test func aBridgedTextAndANativeCopyWithTheSameBytesAreOneText() throws {
      let bridged = NSString(string: Self.nonAsciiText) as String
      try #require(bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil)
      let native = String(decoding: Array(Self.nonAsciiText.utf8), as: UTF8.self)
      let bridgedText = ByteExactText(bridged)
      let nativeText = ByteExactText(native)
      var bridgedHasher = Hasher()
      var nativeHasher = Hasher()
      bridgedText.hash(into: &bridgedHasher)
      nativeText.hash(into: &nativeHasher)
      let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
        RemoteVStack {
          RemoteText(bridged)
          RemoteText(native)
        }
      }
      let nonAsciiBytes = Array(Self.nonAsciiText.utf8)

      #expect(bridgedText == nativeText)
      #expect(bridgedHasher.finalize() == nativeHasher.finalize())
      #expect(try textDataBytes(operations(document)).filter { $0 == nonAsciiBytes }.count == 1)
    }
  #endif

  @Test func floatsWithTheSameNaNBitsAreEqualAndHashEqual() {
    let first = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))
    let second = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))

    #expect(first == second)
    #expect(Set([first, second]).count == 1)
  }

  @Test func floatsWithDifferentNaNBitsAreDifferent() {
    let first = RemoteFloat(Float(bitPattern: Self.nanPayloadBits))
    let second = RemoteFloat(Float(bitPattern: Self.otherNanPayloadBits))

    #expect(first != second)
    #expect(Set([first, second]).count == 2)
  }

  @Test func textsJoinedToAHostTextWithDifferentBytesAreTwoExpressionsEachShownAsWritten() throws {
    let name = RemoteString(RemoteVariable(Self.hostTextName, default: Self.hostTextDefault))
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText(name + RemoteString(Self.composedAccent))
        RemoteText(name + RemoteString(Self.decomposedAccent))
      }
    }
    let nameBytes = Array(Self.hostTextDefault.utf8)

    #expect(
      try shownBytes(open(document)) == [
        nameBytes + Self.composedAccentBytes, nameBytes + Self.decomposedAccentBytes,
      ])
  }

  /// A text constant joined after a concatenation that already ends in a constant merges with
  /// it; the merged constant keeps each spelling's own bytes.
  @Test func aConstantAfterAConcatenationEndingInAConstantShowsItsOwnBytes() throws {
    let name = RemoteString(RemoteVariable(Self.hostTextName, default: Self.hostTextDefault))
    let document = RemoteDocument(width: Self.documentWidth, height: Self.documentHeight) {
      RemoteVStack {
        RemoteText("\(name)\(Self.composedAccent)" + RemoteString(Self.sharedSuffix))
        RemoteText("\(name)\(Self.decomposedAccent)" + RemoteString(Self.sharedSuffix))
      }
    }
    let nameBytes = Array(Self.hostTextDefault.utf8)
    let suffix = Array(Self.sharedSuffix.utf8)

    #expect(
      try shownBytes(open(document)) == [
        nameBytes + Self.composedAccentBytes + suffix,
        nameBytes + Self.decomposedAccentBytes + suffix,
      ])
  }
}

#if canImport(Darwin)
  /// Records the largest `malloc` made by the calling thread through libmalloc's `malloc_logger`
  /// hook (`malloc/malloc_private.h`), which sees every allocation, even one freed at once.
  private enum AllocationRecorder {
    typealias Logger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

    /// Event flags of libmalloc `malloc.c` (`stack_logging.h`): an allocate, a deallocate, and a
    /// realloc, which is both.
    fileprivate static let allocationFlag: UInt32 = 2
    fileprivate static let deallocationFlag: UInt32 = 4
    /// Guards the three statics below: the hook reads them on every allocating thread while the
    /// test thread writes them. An unfair lock never allocates, so it is safe inside `malloc`.
    nonisolated(unsafe) private static let lock: UnsafeMutablePointer<os_unfair_lock> = {
      let pointer = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
      pointer.initialize(to: os_unfair_lock())
      return pointer
    }()
    nonisolated(unsafe) private static var recordingThread: pthread_t?
    nonisolated(unsafe) private static var previousLogger: Logger?
    nonisolated(unsafe) private static var largest = 0

    /// The hook that records; installed over whatever logger was there before.
    private static let recordingHook: Logger = { type, first, second, third, result, frames in
      os_unfair_lock_lock(lock)
      if type & allocationFlag != 0, pthread_equal(pthread_self(), recordingThread) != 0 {
        // A realloc carries the old pointer second and the new size third.
        let size = type & deallocationFlag != 0 ? third : second
        largest = max(largest, Int(size))
      }
      let chained = previousLogger
      os_unfair_lock_unlock(lock)
      chained?(type, first, second, third, result, frames)
    }

    static func largestAllocation(during body: () -> Void) throws -> Int {
      let hook = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger"))
      let slot = hook.assumingMemoryBound(to: Logger?.self)
      let previous = slot.pointee
      defer { slot.pointee = previous }
      // A leftover recorder hook would chain to itself forever.
      os_unfair_lock_lock(lock)
      previousLogger = previous.flatMap { isRecordingHook($0) ? nil : $0 }
      largest = 0
      recordingThread = pthread_self()
      os_unfair_lock_unlock(lock)
      slot.pointee = recordingHook
      body()
      os_unfair_lock_lock(lock)
      defer { os_unfair_lock_unlock(lock) }
      return largest
    }

    private static func isRecordingHook(_ logger: Logger) -> Bool {
      unsafeBitCast(logger, to: UInt.self) == unsafeBitCast(recordingHook, to: UInt.self)
    }
  }
#endif
