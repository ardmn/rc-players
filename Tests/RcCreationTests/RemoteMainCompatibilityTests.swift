import Foundation
import RcCreation
import RcNativePlayerTestDocuments
import Testing

/// Documents without a Bool read, a toggle or a host comparison encode to main's bytes (e8002caa8),
/// the constant signed-zero folds of `RemoteFloat.min` and `.max` included, or are refused as main
/// refuses them. Documents with one of those write other bytes, which play as main's bytes do.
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

  @Test(arguments: MainDocument.all.filter { $0.writesOwnBytes && $0.view.hostComparison == nil })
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

    for hostValues in comparison.hostValues {
      let shownByMain = try Self.shown(main, comparison: comparison, hostValues: hostValues)
      let shownByLive = try Self.shown(live, comparison: comparison, hostValues: hostValues)
      let shownByRule = [
        comparison.holds(hostValues.left, hostValues.right)
          ? HostComparison.shownWhenTrue : HostComparison.shownWhenFalse
      ]

      #expect(shownByLive == shownByRule, "\(document) with \(hostValues)")
      // Main subtracts the Int operands in 32 bits for the orderings, so it is held to the rule only elsewhere.
      if !comparison.isDifferenceOverflowing(hostValues.left, hostValues.right) {
        #expect(shownByMain == shownByRule, "\(document) with \(hostValues)")
      }
    }
  }

  private static func shown(
    _ document: Data, comparison: HostComparison, hostValues: (left: Int, right: Int)
  ) throws -> [String] {
    try comparison.isFloat
      ? PlayedDocument.shownTexts(
        of: document,
        floats: comparison.hasConstantRight
          ? [comparison.leftName: Float(hostValues.left)]
          : [
            comparison.leftName: Float(hostValues.left),
            comparison.rightName: Float(hostValues.right),
          ])
      : PlayedDocument.shownTexts(
        of: document,
        integers: [
          comparison.leftName: hostValues.left, comparison.rightName: hostValues.right,
        ])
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
  /// Whether this branch writes other bytes than main's: in the Bool read, toggle and comparison
  /// expressions.
  let writesOwnBytes: Bool

  /// The host Bool the documents declare.
  static let hostBool = CompatibilityView.flagVariable.name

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
      "text variable set to a string", .setTextVariableToString,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAANTZXTEAAAAKwAAAAAAAAAA\
        /wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADZgAAAC0AAAADYWJjiQAAAC0AAAAA\
        AAAAAVRmAAAALgAAAANkZWbI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf///\
        /zvVAAAALQAAAC7W+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "text variable set to an empty string", .setTextVariableToEmptyString,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABmAAAAKgAAAANTZXTEAAAAKwAAAAAAAAAA\
        /wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADZgAAAC0AAAADYWJjiQAAAC0AAAAA\
        AAAAAVRmAAAALgAAAADI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAADf////zvV\
        AAAALQAAAC7W+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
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
      "Int > between two host variables", .hostComparison(.intGreater),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAABTIwA\
        AAArAAAAAokAAAArAAAABAAAAAFSkAAAACwAAAAvAAAABgAAACoAAAArAAEAAgABABQAAAAAAAEADmYAAAAtAAAA\
        Am5vxAAAAC4AAAAAAAAAAP8AAAD/////UQAAAC8AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAw\
        AAAAA3llc8j/////2f////7/////AAAAAQAAAAQAAAAsyf////3K/////P////8AAAABAAAABMn////70P////r/\
        ////AAAALQAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////nW1tbWyv////j/////AAAAAQAAAATJ\
        ////99D////2/////wAAADAAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////8n////11tbW1tbW1g==
        """)),
    MainDocument(
      "Int <= between two host variables", .hostComparison(.intAtMost),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAABTIwA\
        AAArAAAAAokAAAArAAAABAAAAAFSkAAAACwAAADeAAAACAAAAAEAAAAqAAAAKwABAAIAAQAUAAAAAAABAA4AAQAC\
        ZgAAAC0AAAACbm/EAAAALgAAAAAAAAAA/wAAAP////9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAADAAAAADeWVzyP/////Z/////v////8AAAABAAAABAAAACzJ/////cr////8/////wAAAAEAAAAEyf//\
        //vQ////+v////8AAAAtAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8A\
        AAABAAAABMn////30P////b/////AAAAMAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW1tbW\
        1tbW
        """)),
    MainDocument(
      "Int == between two host variables", .hostComparison(.intEqual),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAABTIwA\
        AAArAAAAAokAAAArAAAABAAAAAFSkAAAACwAAAB+AAAABwAAAAEAAAAqAAAAKwABAAIAAQAUAAEAEAABAAJmAAAA\
        LQAAAAJub8QAAAAuAAAAAAAAAAD/AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAANm\
        AAAAMAAAAAN5ZXPI/////9n////+/////wAAAAEAAAAEAAAALMn////9yv////z/////AAAAAQAAAATJ////+9D/\
        ///6/////wAAAC0AAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr////4/////wAAAAEA\
        AAAEyf////fQ////9v////8AAAAwAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "Int != between two host variables", .hostComparison(.intNotEqual),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAABTIwA\
        AAArAAAAAokAAAArAAAABAAAAAFSkAAAACwAAAAfAAAABQAAACoAAAArAAEAAgABABQAAQAQZgAAAC0AAAACbm/E\
        AAAALgAAAAAAAAAA/wAAAP////9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADZgAAADAAAAAD\
        eWVzyP/////Z/////v////8AAAABAAAABAAAACzJ/////cr////8/////wAAAAEAAAAEyf////vQ////+v////8A\
        AAAtAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8AAAABAAAABMn////3\
        0P////b/////AAAAMAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW1tbW1tbW
        """)),
    MainDocument(
      "float > between two host variables", .hostComparison(.floatGreater),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABQAAAAKj+AAACJAAAAKgAAAAEAAAACTEZQ\
        AAAAK0AAAACJAAAAKwAAAAEAAAACUkZRAAAALAAAAAb/gAAq/4AAK/+xAAL/sQALAAAAAP+xAAdmAAAALQAAAAJu\
        b8QAAAAuAAAAAAAAAAD/AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAANmAAAAMAAA\
        AAN5ZXPI/////9n////+/////wAAAAEAAAAEAAAALMn////9yv////z/////AAAAAQAAAATJ////+9D////6////\
        /wAAAC0AAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr////4/////wAAAAEAAAAEyf//\
        //fQ////9v////8AAAAwAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "float >= between two host variables", .hostComparison(.floatAtLeast),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABQAAAAKkAAAACJAAAAKgAAAAEAAAACUkZQ\
        AAAAKz+AAACJAAAAKwAAAAEAAAACTEZRAAAALAAAAAb/gAAq/4AAK/+xAAL/sQALAAAAAP+xAAeQAAAALQAAAAYA\
        AAADAAAAAQAAACwAAQACZgAAAC4AAAACbm/EAAAALwAAAAAAAAAA/wAAAP////9RAAAAMAAAAAdBiAAA/4AAIf+A\
        ABtBYAAA/7EAA/+xAAT/sQADZgAAADEAAAADeWVzyP/////Z/////v////8AAAABAAAABAAAAC3J/////cr////8\
        /////wAAAAEAAAAEyf////vQ////+v////8AAAAuAAAAL/+AADAAAAAAQ8gAAP////8AAQAFAAAAA3/////J////\
        +dbW1tbK////+P////8AAAABAAAABMn////30P////b/////AAAAMQAAAC//gAAwAAAAAEPIAAD/////AAEABQAA\
        AAN/////yf////XW1tbW1tbW
        """)),
    MainDocument(
      "float <= between a host variable and a constant", .hostComparison(.floatAtMostConstant),
      writesOwnBytes: true,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABaAAGAAQAAADIBAcABD+AAABQAAAAKj+AAACJAAAAKgAAAAEAAAACTEZR\
        AAAAKwAAAAb/gAAqQAAAAP+xAAL/sQALAAAAAP+xAAeQAAAALAAAAAYAAAADAAAAAQAAACsAAQACZgAAAC0AAAAC\
        bm/EAAAALgAAAAAAAAAA/wAAAP////9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADZgAAADAA\
        AAADeWVzyP/////Z/////v////8AAAABAAAABAAAACzJ/////cr////8/////wAAAAEAAAAEyf////vQ////+v//\
        //8AAAAtAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3/////J////+dbW1tbK////+P////8AAAABAAAABMn/\
        ///30P////b/////AAAAMAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////yf////XW1tbW1tbW
        """)),
    MainDocument(
      "maximumWidth of max(-0, 0)", .maximumWidth(.max(negativeZero, zero)),
      main: .refused(.nonFiniteValue)),
  ]
}

/// A comparison of two host variables, or of a host float and a constant, which no document written
/// at compile time can fold.
enum HostComparison: Sendable, CaseIterable {
  case intLess, intAtLeast, intGreater, intAtMost, intEqual, intNotEqual
  case floatLess, floatAtMost, floatGreater, floatAtLeast, floatAtMostConstant

  static let shownWhenTrue = "yes"
  static let shownWhenFalse = "no"

  private static let leftIntName = "L"
  private static let rightIntName = "R"
  private static let leftFloatName = "LF"
  private static let rightFloatName = "RF"

  /// The host values a document is played with: the left one below, at and above the right one.
  static let rightValue = 2
  static let leftValues = [1, 2, 3]

  /// Int operand pairs at the 32-bit limits: the difference `right - left` overflows for the first and
  /// last, and is exactly Int32.min (so does not overflow) for the middle one; `left - right`
  /// overflows for all three.
  static let smallestInt32 = Int(Int32.min)
  static let largestInt32 = Int(Int32.max)
  static let extremeIntValues = [
    (left: smallestInt32, right: 1), (left: largestInt32, right: -1),
    (left: largestInt32, right: -2),
  ]

  /// The host values the document is played with, `(left, right)` pairs.
  var hostValues: [(left: Int, right: Int)] {
    Self.leftValues.map { (left: $0, right: Self.rightValue) }
      + (isFloat ? [] : Self.extremeIntValues)
  }

  /// Whether main's Int32 subtraction overflows for these operands: `right - left` for `<` and
  /// `>=`, `left - right` for `>` and `<=`; `==` and `!=` do not subtract.
  func isDifferenceOverflowing(_ left: Int, _ right: Int) -> Bool {
    guard let left32 = Int32(exactly: left), let right32 = Int32(exactly: right) else {
      return false
    }
    return switch self {
    case .intLess, .intAtLeast: right32.subtractingReportingOverflow(left32).overflow
    case .intGreater, .intAtMost: left32.subtractingReportingOverflow(right32).overflow
    case .intEqual, .intNotEqual, .floatLess, .floatAtMost, .floatGreater, .floatAtLeast,
      .floatAtMostConstant:
      false
    }
  }

  private static let leftInt = RemoteInt(RemoteVariable(leftIntName, default: 1))
  private static let rightInt = RemoteInt(RemoteVariable(rightIntName, default: 2))
  private static let leftFloat = RemoteFloat(RemoteVariable(leftFloatName, default: 1.0))
  private static let rightFloat = RemoteFloat(RemoteVariable(rightFloatName, default: 2.0))

  var isFloat: Bool {
    switch self {
    case .intLess, .intAtLeast, .intGreater, .intAtMost, .intEqual, .intNotEqual: false
    case .floatLess, .floatAtMost, .floatGreater, .floatAtLeast, .floatAtMostConstant: true
    }
  }

  /// The right operand is the constant `rightValue`, not a host variable.
  var hasConstantRight: Bool { self == .floatAtMostConstant }

  /// The host variable names, left and right of the operator.
  var leftName: String { isFloat ? Self.leftFloatName : Self.leftIntName }
  var rightName: String { isFloat ? Self.rightFloatName : Self.rightIntName }

  var condition: RemoteBool {
    switch self {
    case .intLess: Self.leftInt < Self.rightInt
    case .intAtLeast: Self.leftInt >= Self.rightInt
    case .intGreater: Self.leftInt > Self.rightInt
    case .intAtMost: Self.leftInt <= Self.rightInt
    case .intEqual: Self.leftInt == Self.rightInt
    case .intNotEqual: Self.leftInt != Self.rightInt
    case .floatLess: Self.leftFloat < Self.rightFloat
    case .floatAtMost: Self.leftFloat <= Self.rightFloat
    case .floatGreater: Self.leftFloat > Self.rightFloat
    case .floatAtLeast: Self.leftFloat >= Self.rightFloat
    case .floatAtMostConstant: Self.leftFloat <= RemoteFloat(Float(Self.rightValue))
    }
  }

  /// What the operator gives for host values `left` and `right`.
  func holds(_ left: Int, _ right: Int) -> Bool {
    switch self {
    case .intLess, .floatLess: left < right
    case .intAtLeast, .floatAtLeast: left >= right
    case .intGreater, .floatGreater: left > right
    case .intAtMost, .floatAtMost, .floatAtMostConstant: left <= right
    case .intEqual: left == right
    case .intNotEqual: left != right
    }
  }
}

/// The documents of the comparison: writes and reads of each variable kind, and each use of a float.
enum CompatibilityView: Sendable {
  case buttonWritingEveryKind, modifierAndIncrement, bindingReadBack, conflictingDefaults
  case integerBeyondInt32
  case setTextVariableToString, setTextVariableToEmptyString
  case action(RemoteFloat)
  case text(RemoteFloat)
  case condition(RemoteFloat)
  case minimumWidth(RemoteFloat)
  case maximumWidth(RemoteFloat)
  case hostComparison(HostComparison)

  var hostComparison: HostComparison? {
    if case .hostComparison(let comparison) = self { comparison } else { nil }
  }

  static let flagVariable = RemoteVariable("B", default: false)
  private static let flag = RemoteBinding(flagVariable)
  private static let count = RemoteBinding(RemoteVariable("I", default: 0))
  private static let level = RemoteBinding(RemoteVariable("F", default: 1.5))
  private static let title = RemoteBinding(RemoteVariable("S", default: "abc"))
  private static let text = RemoteVariable("T", default: "abc")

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
    case .setTextVariableToString: RemoteButton("Set", action: .set(Self.text, to: "def"))
    case .setTextVariableToEmptyString: RemoteButton("Set", action: .set(Self.text, to: ""))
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
