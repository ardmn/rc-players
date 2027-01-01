import Foundation
import RcCreation
import RcCreationAppleUI
import Testing

/// Without a theme, and in the theme of iOS 18, every built-in view writes the document main
/// wrote before there were themes (``RecordedMain``), but for the grey of a switch that is off.
@Suite struct RemoteThemeMainDocumentTests {
  private func recorded(_ base64: String?) throws -> [UInt8] {
    let text = try #require(base64)
    return [UInt8](try #require(Data(base64Encoded: text, options: .ignoreUnknownCharacters)))
  }

  /// `reader` enabled and disabled, as main was recorded.
  private func document(
    _ reader: ThemeReader, inside layers: [ThemeLayer] = []
  ) -> RemoteDocument {
    RemoteDocument(width: ThemeSession.documentWidth, height: ThemeSession.documentHeight) {
      RemoteVStack {
        reader.view
        reader.view.disabled()
      }
      .inside(layers)
    }
  }

  @RemoteViewBuilder private var widgetContent: some RemoteView {
    ThemeReader.text.view
    ThemeReader.borderlessButton.view
  }

  private static let switches: [ThemeReader] = [.switchOn, .switchOff]
  private static let others = ThemeReader.builtIn.filter { !switches.contains($0) }

  @Test(arguments: others)
  func aViewWithoutAThemeWritesMainsDocument(reader: ThemeReader) throws {
    #expect(try document(reader).encode() == recorded(RecordedMain.views[reader]))
  }

  @Test(arguments: others)
  func aViewInTheThemeOfIOS18WritesMainsDocument(reader: ThemeReader) throws {
    #expect(
      try document(reader, inside: [.theme(.iOS18)]).encode()
        == recorded(RecordedMain.views[reader]))
  }

  /// Main drew the track in `systemFill`, which is darker than the track of iOS 18.
  @Test(arguments: switches)
  func aSwitchWithMainsGreyWritesMainsDocument(reader: ThemeReader) throws {
    let systemFill = ExpectedColor.pair(0x787880, 0.2, dark: 0x787880, 0.36)
    let mainsGrey = ThemeLayer.field(.toggleOff, ThemeFieldValue(color: systemFill, length: 0))

    #expect(
      try document(reader, inside: [mainsGrey]).encode() == recorded(RecordedMain.views[reader]))
    #expect(try document(reader).encode() == document(reader, inside: [.theme(.iOS18)]).encode())
  }

  @Test(arguments: [[], [ThemeLayer.theme(.iOS18)]])
  func aHomeScreenWidgetWritesMainsDocument(layers: [ThemeLayer]) throws {
    let widget = RemoteWidget(family: .systemSmall) {
      RemoteVStack { widgetContent }.inside(layers)
    }

    #expect(try widget.encode() == recorded(RecordedMain.homeScreenWidget))
  }

  /// Without a divider: main drew it in the separator's grey, vibrant draws it in white.
  @Test func anAccessoryWidgetWritesMainsDocument() throws {
    let widget = RemoteWidget(family: .accessoryRectangular) { RemoteVStack { widgetContent } }

    #expect(try widget.encode() == recorded(RecordedMain.accessoryWidget))
  }
}
