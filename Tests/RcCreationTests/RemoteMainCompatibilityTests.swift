import Foundation
import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
@_spi(RemoteComposeController) import RcNativePlayerTestDocuments
import Testing

/// Documents without a Bool read or a toggle encode to main's bytes (e8002caa8), the constant
/// signed-zero folds of `RemoteFloat.min` and `.max` included, or are refused as main refuses them.
/// Documents with a Bool read or a toggle write other bytes, which play as main's bytes do.
@Suite struct RemoteMainCompatibilityTests {
  @Test(arguments: MainDocument.all.filter { !$0.writesOwnBytes })
  func aDocumentWithoutABoolReadEncodesAsMainDoes(_ document: MainDocument) {
    #if _pointerBitWidth(_32)
      // Every Int fits on the wire on this platform.
      if case .integerBeyondInt32 = document.view { return }
    #endif
    let encoded = Result { () throws(RemoteEncodingError) in try document.view.encode() }

    switch (encoded, document.main) {
    case (.success(let bytes), .base64(let main)):
      #expect(Data(bytes).base64EncodedString() == main)
    case (.failure(let error), .refused(let main)): #expect(error == main)
    default: Issue.record("\(document) gives \(encoded), main gives \(document.main)")
    }
  }

  @Test(arguments: MainDocument.all.filter(\.writesOwnBytes))
  func aDocumentWithABoolReadPlaysAsMainsDoes(_ document: MainDocument) throws {
    guard case .base64(let mainBase64) = document.main else {
      Issue.record("\(document) is refused by main, so there is no main document to play")
      return
    }
    let main = try #require(Data(base64Encoded: mainBase64))
    let live = Data(try document.view.encode())

    #expect(
      try PlayedDocument.observations(of: live, hostBool: MainDocument.hostBool)
        == PlayedDocument.observations(of: main, hostBool: MainDocument.hostBool))
  }

  @Test(arguments: MainDocument.all.filter { $0.view.hostComparison != nil })
  func aComparisonOfTwoHostValuesShowsWhatMainShows(_ document: MainDocument) throws {
    let comparison = try #require(document.view.hostComparison)
    guard case .base64(let mainBase64) = document.main else {
      Issue.record("\(document) is refused by main, so there is no main document to play")
      return
    }
    let main = try #require(Data(base64Encoded: mainBase64))
    let live = Data(try document.view.encode())

    for left in HostComparison.leftValues {
      let hostValues = (left: left, right: HostComparison.rightValue)
      let shownByMain = try Self.shown(main, comparison: comparison, hostValues: hostValues)
      let shownByLive = try Self.shown(live, comparison: comparison, hostValues: hostValues)

      #expect(shownByLive == shownByMain, "\(document) with \(hostValues)")
      #expect(
        shownByMain
          == [
            comparison.holds(hostValues.left, hostValues.right)
              ? HostComparison.shownWhenTrue : HostComparison.shownWhenFalse
          ], "\(document) with \(hostValues)")
    }
  }

  private static func shown(
    _ document: Data, comparison: HostComparison, hostValues: (left: Int, right: Int)
  ) throws -> [String] {
    try comparison.isFloat
      ? PlayedDocument.shownTexts(
        of: document,
        floats: [
          comparison.leftName: Float(hostValues.left),
          comparison.rightName: Float(hostValues.right),
        ])
      : PlayedDocument.shownTexts(
        of: document,
        integers: [
          comparison.leftName: hostValues.left, comparison.rightName: hostValues.right,
        ])
  }

  /// Any value but the counter's default 0, so a tap that happened would show as a write.
  private static let buttonWrittenValue = 4

  private static let tapCountName = "hiddenButtonTapCount"

  private static func writtenValues(containerVisibility: RemoteVisibility) throws
    -> [String: NativeSwiftNamedValue]
  {
    let tapCount = RemoteVariable(tapCountName, default: 0)
    let document = try RemoteDocument(width: 360, height: 200) {
      RemoteVStack {
        RemoteButton(
          "Hidden button",
          action: RemoteBinding(tapCount).set(to: RemoteInt(Self.buttonWrittenValue)))
      }.visibility(containerVisibility)
    }.encode()
    return try PlayedDocument.writtenValues(
      of: Data(document), hostBool: MainDocument.hostBool)
  }

  @Test func playedJourneySkipsAnInvisibleContainer() throws {
    let writes = try Self.writtenValues(containerVisibility: .invisible)

    #expect(writes[Self.tapCountName] == nil)
  }

  @Test func playedJourneyTapsAVisibleButtonWritingTheSameCounter() throws {
    let writes = try Self.writtenValues(containerVisibility: .visible)

    #expect(writes[Self.tapCountName] == .integer(Self.buttonWrittenValue))
  }
}

/// A document and what main's writer made of it.
struct MainDocument: Sendable, CustomTestStringConvertible {
  enum Encoding: Sendable {
    case base64(String)
    case refused(RemoteEncodingError)
  }

  let testDescription: String
  let view: CompatibilityView
  let main: Encoding
  /// Whether this branch writes other bytes than main's, in the Bool read and toggle expressions.
  let writesOwnBytes: Bool

  /// The host Bool the documents declare.
  static let hostBool = "B"

  init(
    _ testDescription: String, _ view: CompatibilityView, writesOwnBytes: Bool = false,
    main: Encoding
  ) {
    self.testDescription = testDescription
    self.view = view
    self.writesOwnBytes = writesOwnBytes
    self.main = main
  }

  static let zero = RemoteFloat(0.0)
  static let negativeZero = RemoteFloat(-0.0)

  static let all: [MainDocument] = [
    MainDocument(
      "button writing every kind", .buttonWritingEveryKind,
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAAVDbGlja8QAAAArAAAA\
        AAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAOMAAAALQAAAACJAAAA\
        LQAAAAQAAAABQpAAAAAuAAAABgAAAAMAAAABAAAALQABAAKMAAAALwAAAACJAAAALwAAAAQAAAABSVAAAAAw\
        P8AAAIkAAAAwAAAAAQAAAAFGZgAAADEAAAADYWJjiQAAADEAAAAAAAAAAVNmAAAAMgAAAANkZWbI/////9D/\
        ///+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////zvaAAAAAQAAAC0AAAABAAAALtQA\
        AAAtAAAAAdQAAAAvAAAABN4AAAAwQCAAANUAAAAxAAAAMtY6QIAAAECAAABAgAAAQIAAAPoAAAAAAAAAAAAA\
        AAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "modifier and increment", .modifierAndIncrement,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAAZDb3VudCCMAAAAKwAA\
        AACJAAAAKwAAAAQAAAABSYcAAAAs/4AAKwAKAAAAAAAHiAAAAC0AAAAqAAAALMQAAAAuAAAAAAAAAAD/AAAA\
        /////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAANmAAAAMAAAAAlJbmNyZW1lbnSQAAAA\
        MQAAAAUAAAADAAAAKwAAAAEAAQABUAAAADI/wAAAiQAAADIAAAABAAAAAUZRAAAAMwAAAAP/gAAyQAAAAP+x\
        AAPI/////8z////+/////wAAAAIAAAAEAAAAAMn////90P////z/////AAAALQAAAC7/gAAvAAAAAEPIAAD/\
        ////AAEABQAAAAN/////OkBAAABAQAAAQEAAAEBAAADJ////+9bW0P////r/////AAAAMAAAAC7/gAAvAAAA\
        AEPIAAD/////AAEABQAAAAN/////O9oAAAABAAAAKwAAAAEAAAAx4wAAADIAAAAz1voAAAAAAAAAAAAAAAAA\
        AgEByf////nW1tbW1g==
        """)),
    MainDocument(
      "binding read back", .bindingReadBack,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAANVc2XEAAAAKwAAAAAA\
        AAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADUAAAAC0/wAAAiQAAAC0A\
        AAABAAAAAUZRAAAALgAAAAH/gAAtjAAAAC8AAAAAiQAAAC8AAAAEAAAAAUmQAAAAMAAAAAEAAAABAAAAL8j/\
        ////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////O+MAAAAtAAAALtoAAAAB\
        AAAALwAAAAEAAAAw1voAAAAAAAAAAAAAAAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "conflicting defaults", .conflictingDefaults, main: .refused(.conflictingVariable(name: "S"))),
    MainDocument(
      "integer beyond Int32", .integerBeyondInt32, main: .refused(.integerOutOfRange(.max))),
    MainDocument(
      "action of min(0, -0)", .action(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARaZXJvxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA1AAAAAtP8AAAIkAAAAt\
        AAAAAQAAAAFGyP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////873gAA\
        AC0AAAAA1voAAAAAAAAAAAAAAAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "text of min(0, -0)", .text(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACHAAAAKgAAAAAACQABAAAAB8QAAAAr\
        AAAAAAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPI/////9D////+\
        /////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////8n////91tbW
        """)),
    MainDocument(
      "condition of min(0, -0)", .condition(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAABmAAAAKwAAAARwbHVz\
        xAAAACwAAAAAAAAAAP8AAAD/////UQAAAC0AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAu\
        AAAABW1pbnVzyP/////Z/////v////8AAAABAAAABAAAACrJ/////cr////8/////wAAAAEAAAAEyf////vQ\
        ////+v////8AAAArAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAALgAAACz/gAAtAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW\
        1tbW1tbW
        """)),
    MainDocument(
      "minimumWidth of min(0, -0)", .minimumWidth(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARTaXplxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/////0P////7/////\
        AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAA/gAAAyf////3W1tY=
        """)),
    MainDocument(
      "maximumWidth of min(0, -0)", .maximumWidth(.min(zero, negativeZero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "action of max(0, -0)", .action(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARaZXJvxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA1AAAAAtP8AAAIkAAAAt\
        AAAAAQAAAAFGyP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////873gAA\
        AC2AAAAA1voAAAAAAAAAAAAAAAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "text of max(0, -0)", .text(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACHAAAAKoAAAAAACQABAAAAB8QAAAAr\
        AAAAAAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPI/////9D////+\
        /////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////8n////91tbW
        """)),
    MainDocument(
      "condition of max(0, -0)", .condition(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAFmAAAAKwAAAARwbHVz\
        xAAAACwAAAAAAAAAAP8AAAD/////UQAAAC0AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAu\
        AAAABW1pbnVzyP/////Z/////v////8AAAABAAAABAAAACrJ/////cr////8/////wAAAAEAAAAEyf////vQ\
        ////+v////8AAAArAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAALgAAACz/gAAtAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW\
        1tbW1tbW
        """)),
    MainDocument(
      "minimumWidth of max(0, -0)", .minimumWidth(.max(zero, negativeZero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "maximumWidth of max(0, -0)", .maximumWidth(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARTaXplxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/////0P////7/////\
        AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAAAAAAAyf////3W1tY=
        """)),
    MainDocument(
      "action of min(-0, 0)", .action(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARaZXJvxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA1AAAAAtP8AAAIkAAAAt\
        AAAAAQAAAAFGyP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////873gAA\
        AC2AAAAA1voAAAAAAAAAAAAAAAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "text of min(-0, 0)", .text(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACHAAAAKoAAAAAACQABAAAAB8QAAAAr\
        AAAAAAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPI/////9D////+\
        /////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////8n////91tbW
        """)),
    MainDocument(
      "condition of min(-0, 0)", .condition(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAFmAAAAKwAAAARwbHVz\
        xAAAACwAAAAAAAAAAP8AAAD/////UQAAAC0AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAu\
        AAAABW1pbnVzyP/////Z/////v////8AAAABAAAABAAAACrJ/////cr////8/////wAAAAEAAAAEyf////vQ\
        ////+v////8AAAArAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAALgAAACz/gAAtAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW\
        1tbW1tbW
        """)),
    MainDocument(
      "minimumWidth of min(-0, 0)", .minimumWidth(.min(negativeZero, zero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "maximumWidth of min(-0, 0)", .maximumWidth(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARTaXplxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/////0P////7/////\
        AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAAAAAAAyf////3W1tY=
        """)),
    MainDocument(
      "action of max(-0, 0)", .action(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARaZXJvxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA1AAAAAtP8AAAIkAAAAt\
        AAAAAQAAAAFGyP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////873gAA\
        AC0AAAAA1voAAAAAAAAAAAAAAAAAAgEByf////3W1tY=
        """)),
    MainDocument(
      "text of max(-0, 0)", .text(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACHAAAAKgAAAAAACQABAAAAB8QAAAAr\
        AAAAAAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPI/////9D////+\
        /////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////8n////91tbW
        """)),
    MainDocument(
      "condition of max(-0, 0)", .condition(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAABmAAAAKwAAAARwbHVz\
        xAAAACwAAAAAAAAAAP8AAAD/////UQAAAC0AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAu\
        AAAABW1pbnVzyP/////Z/////v////8AAAABAAAABAAAACrJ/////cr////8/////wAAAAEAAAAEyf////vQ\
        ////+v////8AAAArAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAALgAAACz/gAAtAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW\
        1tbW1tbW
        """)),
    MainDocument(
      "minimumWidth of max(-0, 0)", .minimumWidth(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAARTaXplxAAAACsAAAAA\
        AAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/////0P////7/////\
        AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAA/gAAAyf////3W1tY=
        """)),
    MainDocument(
      "Int < between two host variables", .hostComparison(.intLess),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAKJAAAAKgAAAAQAAAABUowA\
        AAArAAAAAYkAAAArAAAABAAAAAFMkAAAACwAAAAvAAAABgAAACoAAAArAAEAAgABABQAAAAAAAEADmYAAAAtAAAA\
        Am5vxAAAAC4AAAAAAAAAAP8AAAD/////UQAAAC8AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAw\
        AAAAA3llc8j/////2f////7/////AAAAAQAAAAQAAAAsyf////3K/////P////8AAAABAAAABMn////70P////r/\
        ////AAAALQAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////nW1tbWyv////j/////AAAAAQAAAATJ\
        ////99D////2/////wAAADAAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////8n////11tbW1tbW1g==
        """)),
    MainDocument(
      "Int >= between two host variables", .hostComparison(.intAtLeast),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAKJAAAAKgAAAAQAAAABUowA\
        AAArAAAAAYkAAAArAAAABAAAAAFMkAAAACwAAADeAAAACAAAAAEAAAAqAAAAKwABAAIAAQAUAAAAAAABAA4AAQAC\
        ZgAAAC0AAAACbm/EAAAALgAAAAAAAAAA/wAAAP////9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAADAAAAADeWVzyP/////Z/////v////8AAAABAAAABAAAACzJ/////cr////8/////wAAAAEAAAAEyf//\
        //vQ////+v////8AAAAtAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAAMAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW1tbW\
        1tbW
        """)),
    MainDocument(
      "float < between two host variables", .hostComparison(.floatLess),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABQAAAAKkAAAACJAAAAKgAAAAEAAAACUkZQ\
        AAAAKz+AAACJAAAAKwAAAAEAAAACTEZRAAAALAAAAAb/gAAq/4AAK/+xAAL/sQALAAAAAP+xAAdmAAAALQAAAAJu\
        b8QAAAAuAAAAAAAAAAD/AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAANmAAAAMAAA\
        AAN5ZXPI/////9n////+/////wAAAAEAAAAEAAAALMn////9yv////z/////AAAAAQAAAATJ////+9D////6////\
        /wAAAC0AAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr////4/////wAAAAEAAAAEyf//\
        //fQ////9v////8AAAAwAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "float <= between two host variables", .hostComparison(.floatAtMost),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABQAAAAKj+AAACJAAAAKgAAAAEAAAACTEZQ\
        AAAAK0AAAACJAAAAKwAAAAEAAAACUkZRAAAALAAAAAb/gAAq/4AAK/+xAAL/sQALAAAAAP+xAAeQAAAALQAAAAYA\
        AAADAAAAAQAAACwAAQACZgAAAC4AAAACbm/EAAAALwAAAAAAAAAA/wAAAP////9RAAAAMAAAAAdBiAAA/4AAIf+A\
        ABtBYAAA/7EAA/+xAAT/sQADZgAAADEAAAADeWVzyP/////Z/////v////8AAAABAAAABAAAAC3J/////cr////8\
        /////wAAAAEAAAAEyf////vQ////+v////8AAAAuAAAAL/+AADAAAAAAQ8gAAP////8AAQAFAAAAA3/////J////\
        +dbW1tbK////+P////8AAAABAAAABMn////30P////b/////AAAAMQAAAC//gAAwAAAAAEPIAAD/////AAEABQAA\
        AAN/////yf////XW1tbW1tbW
        """)),
    MainDocument(
      "maximumWidth of max(-0, 0)", .maximumWidth(.max(negativeZero, zero)),
      main: .refused(.nonFiniteValue)),
  ]
}

/// A comparison of two host variables, which no document written at compile time can fold.
enum HostComparison: Sendable, CaseIterable {
  case intLess, intAtLeast, floatLess, floatAtMost

  static let shownWhenTrue = "yes"
  static let shownWhenFalse = "no"

  private static let leftIntName = "L"
  private static let rightIntName = "R"
  private static let leftFloatName = "LF"
  private static let rightFloatName = "RF"

  /// The host values a document is played with: the left one below, at and above the right one.
  static let rightValue = 2
  static let leftValues = [1, 2, 3]

  private static let leftInt = RemoteInt(RemoteVariable(leftIntName, default: 1))
  private static let rightInt = RemoteInt(RemoteVariable(rightIntName, default: 2))
  private static let leftFloat = RemoteFloat(RemoteVariable(leftFloatName, default: 1.0))
  private static let rightFloat = RemoteFloat(RemoteVariable(rightFloatName, default: 2.0))

  var isFloat: Bool { self == .floatLess || self == .floatAtMost }

  /// The host variable names, left and right of the operator.
  var leftName: String { isFloat ? Self.leftFloatName : Self.leftIntName }
  var rightName: String { isFloat ? Self.rightFloatName : Self.rightIntName }

  var condition: RemoteBool {
    switch self {
    case .intLess: Self.leftInt < Self.rightInt
    case .intAtLeast: Self.leftInt >= Self.rightInt
    case .floatLess: Self.leftFloat < Self.rightFloat
    case .floatAtMost: Self.leftFloat <= Self.rightFloat
    }
  }

  /// What the operator gives for host values `left` and `right`.
  func holds(_ left: Int, _ right: Int) -> Bool {
    switch self {
    case .intLess, .floatLess: left < right
    case .intAtLeast: left >= right
    case .floatAtMost: left <= right
    }
  }
}

/// The documents of the comparison: writes and reads of each variable kind, and each use of a float.
enum CompatibilityView: Sendable {
  case buttonWritingEveryKind, modifierAndIncrement, bindingReadBack, conflictingDefaults
  case integerBeyondInt32
  case action(RemoteFloat)
  case text(RemoteFloat)
  case condition(RemoteFloat)
  case minimumWidth(RemoteFloat)
  case maximumWidth(RemoteFloat)
  case hostComparison(HostComparison)

  var hostComparison: HostComparison? {
    if case .hostComparison(let comparison) = self { comparison } else { nil }
  }

  private static let flag = RemoteBinding(RemoteVariable("B", default: false))
  private static let count = RemoteBinding(RemoteVariable("I", default: 0))
  private static let level = RemoteBinding(RemoteVariable("F", default: 1.5))
  private static let title = RemoteBinding(RemoteVariable("S", default: "abc"))

  func encode() throws(RemoteEncodingError) -> [UInt8] {
    try RemoteDocument(width: 360, height: 200) { body }.encode()
  }

  @RemoteViewBuilder private var body: some RemoteView {
    switch self {
    case .buttonWritingEveryKind:
      RemoteButton(
        "Click", action: Self.flag.toggle(), Self.flag.set(to: true), Self.count.set(to: 4),
        Self.level.set(to: 2.5), Self.title.set(to: "def")
      ).buttonStyle(PaddedButtonStyle())
    case .modifierAndIncrement:
      RemoteVStack {
        CountRow.row(Self.count.wrappedValue).modifier(PaddedModifier())
        RemoteButton(
          "Increment", action: Self.count.set(to: Self.count.wrappedValue + 1),
          Self.level.set(to: Self.level.wrappedValue * 2))
      }
    case .bindingReadBack:
      RemoteButton(
        "Use", action: Self.level.set(to: Self.level.wrappedValue),
        Self.count.set(to: Self.count.wrappedValue))
    case .conflictingDefaults:
      RemoteVStack {
        RemoteText(Self.title.wrappedValue)
        RemoteText(RemoteVariable("S", default: "xyz"))
      }
    case .integerBeyondInt32: RemoteButton("Range", action: Self.count.set(to: RemoteInt(Int.max)))
    case .action(let number): RemoteButton("Zero", action: Self.level.set(to: number))
    case .text(let number): RemoteText(RemoteString(number, decimals: 1))
    case .condition(let number):
      RemoteIf((1 / number) < 0) {
        RemoteText("minus")
      } else: {
        RemoteText("plus")
      }
    case .minimumWidth(let number): RemoteText("Size").frame(width: .min(1 / number, 1))
    case .maximumWidth(let number): RemoteText("Size").frame(width: .max(1 / number, 0))
    case .hostComparison(let comparison):
      RemoteIf(comparison.condition) {
        RemoteText(HostComparison.shownWhenTrue)
      } else: {
        RemoteText(HostComparison.shownWhenFalse)
      }
    }
  }
}

private struct PaddedButtonStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView {
    configuration.label.padding(4)
  }
}

private struct PaddedModifier: RemoteViewModifier {
  func body(content: Content) -> some RemoteView { content.padding(3) }
}

private enum CountRow: RemoteView {
  case row(RemoteInt)

  var body: some RemoteView {
    switch self {
    case .row(let count): RemoteText("Count \(count)")
    }
  }
}
