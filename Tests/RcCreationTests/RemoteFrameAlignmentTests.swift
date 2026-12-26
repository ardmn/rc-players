import Foundation
import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

/// What `frame(..., alignment:)` promises without a picture.
@Suite struct RemoteFrameAlignmentTests {
  private static let side = 200.0

  /// Every `frame` without `alignment:`, recorded from base 8372f297d, before the profile that a
  /// document with an adaptive colour declares.
  private static let bytesWithoutAlignment = """
    AASMAAEAAAABAAAAAAAAAAMABQAEAAAAyAAGAAQAAADIBAcABD+AAABmAAAAKgAAAAFhxAAAACsAAAAAAAAA\
    AP8AAAD/////UQAAACwAAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA2YAAAAtAAAAAWJmAAAALgAA\
    AAFjZgAAAC8AAAABZGYAAAAwAAAAAWVmAAAAMQAAAAFmZgAAADIAAAABZ2YAAAAzAAAAAWhmAAAANAAAAAFp\
    xAAAADUAAAAAAAAAAP//OzD//0U6yP/////Q/////v////8AAAAqAAAAK/+AACwAAAAAQ8gAAP////8AAQAF\
    AAAAA3////8QAAAAAEEgAADJ/////dbW0P////z/////AAAALQAAACv/gAAsAAAAAEPIAAD/////AAEABQAA\
    AAN/////QwAAAABBIAAAyf////vW1tD////6/////wAAAC4AAAAr/4AALAAAAABDyAAA/////wABAAUAAAAD\
    f////xAAAAAAQSAAAEMAAAAAQSAAAMn////51tbQ////+P////8AAAAvAAAAK/+AACwAAAAAQ8gAAP////8A\
    AQAFAAAAA3////8QAAAAAT+AAADJ////99bW0P////b/////AAAAMAAAACv/gAAsAAAAAEPIAAD/////AAEA\
    BQAAAAN/////QwAAAAE/gAAAyf////XW1tD////0/////wAAADEAAAAr/4AALAAAAABDyAAA/////wABAAUA\
    AAADf////xAAAAABP4AAAEMAAAABP4AAAMn////z1tbQ////8v////8AAAAyAAAAK/+AACwAAAAAQ8gAAP//\
    //8AAQAFAAAAA3////8QAAAAAT8AAADJ////8dbW0P////D/////AAAAMwAAACv/gAAsAAAAAEPIAAD/////\
    AAEABQAAAAN/////EAAAAAE/gAAAQwAAAABBIAAAyf///+/W1tD////u/////wAAADQAAAAr/4AALAAAAABD\
    yAAA/////wABAAUAAAADf////xAAAAAAQSAAAEMAAAABP4AAAMn////t1tbK////7P////8AAAABAAAABBAA\
    AAAAQnAAABAAAAAAQiAAAEMAAAAAQaAAADcAAAACAAAANQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADJ\
    ////69bW1g==
    """

  private func document(@RemoteViewBuilder _ content: () -> some RemoteView) -> RemoteDocument {
    RemoteDocument(width: Self.side, height: Self.side, content: content)
  }

  private func encodingError(
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteEncodingError? {
    do {
      _ = try document(content).encode()
      return nil
    } catch {
      return error
    }
  }

  @Test(arguments: [Double.nan, .infinity])
  func aNonFiniteWidthGivesTheSameErrorAsWithoutAlignment(width: Double) throws {
    let expected = try #require(
      encodingError { RemoteColor.red.frame(width: RemoteFloat(width)) })

    let error = encodingError {
      RemoteColor.red.frame(width: RemoteFloat(width), alignment: .leading)
    }

    #expect(error == expected)
  }

  @Test func everyFormSwiftUIHasCompiles() throws {
    let forms = document {
      RemoteText("a").frame(width: 10, alignment: .leading)
      RemoteText("b").frame(height: 10, alignment: .top)
      RemoteText("c").frame(width: 10, height: 10, alignment: .center)
      RemoteText("d").frame(maxWidth: .infinity, alignment: .trailing)
      RemoteText("e").frame(maxHeight: .infinity, alignment: .bottom)
      RemoteText("f").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      RemoteText("g").frame(maxWidth: .fraction(0.5), alignment: .topTrailing)
      RemoteText("h").frame(alignment: .leading)
    }

    #expect(throws: Never.self) { try forms.encode() }
  }

  /// `.red` in light and in dark, big-endian ARGB, as recorded and as written now.
  private static let redWordsSinceBase: [([UInt8], [UInt8])] = [
    ([0xFF, 0xFF, 0x3B, 0x30], [0xFF, 0xFF, 0x38, 0x3C]),  // lint-ok: the colour words
    ([0xFF, 0xFF, 0x45, 0x3A], [0xFF, 0xFF, 0x42, 0x45]),  // lint-ok: the colour words
  ]

  @Test func aFrameWithoutAlignmentWritesTheSameBytesAsBase() throws {
    let unaligned = document {
      RemoteText("a").frame(width: 10)
      RemoteText("b").frame(height: 10)
      RemoteText("c").frame(width: 10, height: 10)
      RemoteText("d").frame(maxWidth: .infinity)
      RemoteText("e").frame(maxHeight: .infinity)
      RemoteText("f").frame(maxWidth: .infinity, maxHeight: .infinity)
      RemoteText("g").frame(maxWidth: .fraction(0.5))
      RemoteText("h").frame(maxWidth: .infinity, height: 10)
      RemoteText("i").frame(width: 10, maxHeight: .infinity)
      RemoteColor.red.frame(width: 40, height: 20).frame(width: 60)
    }

    var base = try #require(Data(base64Encoded: Self.bytesWithoutAlignment))
    // The recorded bytes keep the red of their day; only those two words differ now.
    for (recorded, current) in Self.redWordsSinceBase {
      let recordedRange = try #require(base.firstRange(of: recorded))
      base.replaceSubrange(recordedRange, with: current)
    }
    #expect(try unaligned.encodedData() == documentAddingProfileForColorTheme(to: base))
  }

  // SwiftUI's `minLength` holds along the stack alone.
  @Test func aSpacerInTwoAlignedFramesKeepsItsMinimumToItsRow() throws {
    let row = document {
      RemoteHStack {
        RemoteSpacer(minLength: 30).frame(alignment: .leading).frame(alignment: .leading)
      }
    }

    let operations = try WireDocument.load(from: row.encode()).operations

    let minimumWidths = operations.filter { operation in
      if case .widthInModifierOperation = operation { true } else { false }
    }
    let minimumHeights = operations.filter { operation in
      if case .heightInModifierOperation = operation { true } else { false }
    }
    #expect(minimumWidths.count == 1)
    #expect(minimumHeights.isEmpty)
  }

  // A box around a spacer would not carry its share of the row.
  @Test func aSpacerInTwoAlignedFramesIsWrittenAsInPlainOnes() throws {
    let aligned = document {
      RemoteHStack {
        RemoteSpacer().frame(height: 10, alignment: .top).frame(height: 20, alignment: .top)
      }
    }
    let plain = document {
      RemoteHStack { RemoteSpacer().frame(height: 10).frame(height: 20) }
    }

    let written = try aligned.encodedData()

    #expect(try written == plain.encodedData())
  }

  @Test func theFramesBoxTakesTheViewsZIndex() throws {
    let framed = document {
      RemoteColor.red.zIndex(1).frame(width: 100, height: 60, alignment: .trailing)
    }
    let session = try NativeSwiftDocumentSession.open(data: framed.encodedData())

    let outermost = try #require(try session.snapshot().root.children.first)
    let framedView = outermost.children.first?.children.first

    #expect(outermost.kind == .box)
    #expect(!outermost.children.isEmpty)
    #expect(framedView?.kind == .box)
    #expect(outermost.zIndex == 1)
  }
}
