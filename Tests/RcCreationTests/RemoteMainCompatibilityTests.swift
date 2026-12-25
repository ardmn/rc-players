import Foundation
import RcCreation
import Testing

/// Documents without `RemoteState` encode to main's bytes (e8002caa8), the constant signed-zero
/// folds of `RemoteFloat.min` and `.max` included. A `ColorTheme` adds one header property to them,
/// `DOC_PROFILES`.
@Suite struct RemoteMainCompatibilityTests {
  @Test(arguments: MainDocument.all)
  func documentEncodesAsMainDoes(_ document: MainDocument) {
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

  init(_ testDescription: String, _ view: CompatibilityView, main: Encoding) {
    self.testDescription = testDescription
    self.view = view
    self.main = main
  }

  static let zero = RemoteFloat(0.0)
  static let negativeZero = RemoteFloat(-0.0)

  static let all: [MainDocument] = [
    MainDocument(
      "button writing every kind", .buttonWritingEveryKind,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABUNsaWNr\
        xAAAACsAAAAAAAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA4wAAAAt\
        AAAAAIkAAAAtAAAABAAAAAFCkAAAAC4AAAAGAAAAAwAAAAEAAAAtAAEAAowAAAAvAAAAAIkAAAAvAAAABAAA\
        AAFJUAAAADA/wAAAiQAAADAAAAABAAAAAUZmAAAAMQAAAANhYmOJAAAAMQAAAAAAAAABU2YAAAAyAAAAA2Rl\
        Zsj/////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////O9oAAAABAAAALQAA\
        AAEAAAAu1AAAAC0AAAAB1AAAAC8AAAAE3gAAADBAIAAA1QAAADEAAAAy1jpAgAAAQIAAAECAAABAgAAA+gAA\
        AAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "modifier and increment", .modifierAndIncrement,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABkNvdW50\
        IIwAAAArAAAAAIkAAAArAAAABAAAAAFJhwAAACz/gAArAAoAAAAAAAeIAAAALQAAACoAAAAsxAAAAC4AAAAA\
        AAAAAP8AAAD/////UQAAAC8AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAwAAAACUluY3Jl\
        bWVudJAAAAAxAAAABQAAAAMAAAArAAAAAQABAAFQAAAAMj/AAACJAAAAMgAAAAEAAAABRlEAAAAzAAAAA/+A\
        ADJAAAAA/7EAA8j/////zP////7/////AAAAAgAAAAQAAAAAyf////3Q/////P////8AAAAtAAAALv+AAC8A\
        AAAAQ8gAAP////8AAQAFAAAAA3////86QEAAAEBAAABAQAAAQEAAAMn////71tbQ////+v////8AAAAwAAAA\
        Lv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////872gAAAAEAAAArAAAAAQAAADHjAAAAMgAAADPW+gAAAAAA\
        AAAAAAAAAAACAQHJ////+dbW1tbW
        """)),
    MainDocument(
      "binding read back", .bindingReadBack,
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAAA1VzZcQA\
        AAArAAAAAAAAAAD/AAAA/////1EAAAAsAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAANQAAAALT/A\
        AACJAAAALQAAAAEAAAABRlEAAAAuAAAAAf+AAC2MAAAALwAAAACJAAAALwAAAAQAAAABSZAAAAAwAAAAAQAA\
        AAEAAAAvyP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////874wAAAC0A\
        AAAu2gAAAAEAAAAvAAAAAQAAADDW+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "conflicting defaults", .conflictingDefaults, main: .refused(.conflictingVariable(name: "S"))),
    MainDocument(
      "integer beyond Int32", .integerBeyondInt32, main: .refused(.integerOutOfRange(.max))),
    MainDocument(
      "action of min(0, -0)", .action(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFplcm/E\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADUAAAAC0/\
        wAAAiQAAAC0AAAABAAAAAUbI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAAD\
        f////zveAAAALQAAAADW+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "text of min(0, -0)", .text(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIcAAAAqAAAAAAAJAAEA\
        AAAHxAAAACsAAAAAAAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/\
        ////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////yf////3W1tY=
        """)),
    MainDocument(
      "condition of min(0, -0)", .condition(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAGYAAAAr\
        AAAABHBsdXPEAAAALAAAAAAAAAAA/wAAAP////9RAAAALQAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAAC4AAAAFbWludXPI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAAAQAA\
        AATJ////+9D////6/////wAAACsAAAAs/4AALQAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr/\
        ///4/////wAAAAEAAAAEyf////fQ////9v////8AAAAuAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3//\
        ///J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "minimumWidth of min(0, -0)", .minimumWidth(.min(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFNpemXE\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADyP/////Q\
        /////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAD+AAADJ/////dbW1g==
        """)),
    MainDocument(
      "maximumWidth of min(0, -0)", .maximumWidth(.min(zero, negativeZero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "action of max(0, -0)", .action(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFplcm/E\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADUAAAAC0/\
        wAAAiQAAAC0AAAABAAAAAUbI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAAD\
        f////zveAAAALYAAAADW+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "text of max(0, -0)", .text(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIcAAAAqgAAAAAAJAAEA\
        AAAHxAAAACsAAAAAAAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/\
        ////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////yf////3W1tY=
        """)),
    MainDocument(
      "condition of max(0, -0)", .condition(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAWYAAAAr\
        AAAABHBsdXPEAAAALAAAAAAAAAAA/wAAAP////9RAAAALQAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAAC4AAAAFbWludXPI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAAAQAA\
        AATJ////+9D////6/////wAAACsAAAAs/4AALQAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr/\
        ///4/////wAAAAEAAAAEyf////fQ////9v////8AAAAuAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3//\
        ///J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "minimumWidth of max(0, -0)", .minimumWidth(.max(zero, negativeZero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "maximumWidth of max(0, -0)", .maximumWidth(.max(zero, negativeZero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFNpemXE\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADyP/////Q\
        /////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAAAAAADJ/////dbW1g==
        """)),
    MainDocument(
      "action of min(-0, 0)", .action(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFplcm/E\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADUAAAAC0/\
        wAAAiQAAAC0AAAABAAAAAUbI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAAD\
        f////zveAAAALYAAAADW+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "text of min(-0, 0)", .text(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIcAAAAqgAAAAAAJAAEA\
        AAAHxAAAACsAAAAAAAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/\
        ////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////yf////3W1tY=
        """)),
    MainDocument(
      "condition of min(-0, 0)", .condition(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAWYAAAAr\
        AAAABHBsdXPEAAAALAAAAAAAAAAA/wAAAP////9RAAAALQAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAAC4AAAAFbWludXPI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAAAQAA\
        AATJ////+9D////6/////wAAACsAAAAs/4AALQAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr/\
        ///4/////wAAAAEAAAAEyf////fQ////9v////8AAAAuAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3//\
        ///J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "minimumWidth of min(-0, 0)", .minimumWidth(.min(negativeZero, zero)),
      main: .refused(.nonFiniteValue)),
    MainDocument(
      "maximumWidth of min(-0, 0)", .maximumWidth(.min(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFNpemXE\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADyP/////Q\
        /////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAAAAAADJ/////dbW1g==
        """)),
    MainDocument(
      "action of max(-0, 0)", .action(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFplcm/E\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADUAAAAC0/\
        wAAAiQAAAC0AAAABAAAAAUbI/////9D////+/////wAAACoAAAAr/4AALAAAAABDyAAA/////wABAAUAAAAD\
        f////zveAAAALQAAAADW+gAAAAAAAAAAAAAAAAACAQHJ/////dbW1g==
        """)),
    MainDocument(
      "text of max(-0, 0)", .text(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIcAAAAqAAAAAAAJAAEA\
        AAAHxAAAACsAAAAAAAAAAP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8j/\
        ////0P////7/////AAAAKgAAACv/gAAsAAAAAEPIAAD/////AAEABQAAAAN/////yf////3W1tY=
        """)),
    MainDocument(
      "condition of max(-0, 0)", .condition(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAGYAAAAr\
        AAAABHBsdXPEAAAALAAAAAAAAAAA/wAAAP////9RAAAALQAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/\
        sQADZgAAAC4AAAAFbWludXPI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAAAQAA\
        AATJ////+9D////6/////wAAACsAAAAs/4AALQAAAABDyAAA/////wABAAUAAAADf////8n////51tbW1sr/\
        ///4/////wAAAAEAAAAEyf////fQ////9v////8AAAAuAAAALP+AAC0AAAAAQ8gAAP////8AAQAFAAAAA3//\
        ///J////9dbW1tbW1tY=
        """)),
    MainDocument(
      "minimumWidth of max(-0, 0)", .minimumWidth(.max(negativeZero, zero)),
      main: .base64(
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABaAAGAAQAAADIBAcABD+AAAAADgAEAAACAGYAAAAqAAAABFNpemXE\
        AAAAKwAAAAAAAAAA/wAAAP////9RAAAALAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADyP/////Q\
        /////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAD+AAADJ/////dbW1g==
        """)),
    MainDocument(
      "maximumWidth of max(-0, 0)", .maximumWidth(.max(negativeZero, zero)),
      main: .refused(.nonFiniteValue)),
  ]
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
