import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// The library's own lengths, and that a document without a theme is the author's defaults.
@Suite struct RemoteThemeSpacingDefaultTests {
  private static let themesLength = 24.5

  @Test(arguments: SpacingField.allCases)
  func everySystemThemeHasTheSameLength(field: SpacingField) {
    let expected = ExpectedSpacing.defaultValue(of: field)

    for base in [RemoteBaseTheme.iOS18, .iOS27, RemoteAppleTheme.vibrant.base] {
      #expect(field.amount(in: base) == expected)
    }
    for system in SystemTheme.allCases {
      #expect(field.amount(in: system.theme.base) == expected)
    }
  }

  @Test(arguments: SpacingReader.comparedByBytes)
  func aViewWithoutAThemeIsTheAuthorsDefault(reader: SpacingReader) throws {
    #expect(
      try SpacingDocument.bytes(reader.view)
        == SpacingDocument.bytes(reader.authored(.systemDefault)))
  }

  @Test(arguments: SpacingReader.all)
  func theThemeOfIOS18ChangesNothing(reader: SpacingReader) throws {
    #expect(
      try SpacingDocument.bytes(reader.view.appleTheme(.iOS18))
        == SpacingDocument.bytes(reader.view))
  }

  @Test func aColumnWithoutSpacingKeepsNoGap() throws {
    let column = RemoteVStack {
      SpacingReader.square()
      SpacingReader.square()
    }

    #expect(
      try SpacingDocument.bytes(
        column.environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesLength)))
        == SpacingDocument.bytes(column))
  }

  @Test(arguments: SpacingField.allCases)
  func aClientsComponentReadsTheThemesLength(field: SpacingField) throws {
    let component = SpacingReader.client(field).view
      .environment(field.place, setTo: Self.themesLength)

    #expect(
      try SpacingDocument.bytes(component)
        == SpacingDocument.bytes(
          RemoteColor.black.frame(
            width: RemoteFloat(Self.themesLength), height: SpacingReader.squareSide)))
  }
}
