import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// A stack spacing no row can have stops the document where a view reads it, and only there.
@Suite struct RemoteThemeSpacingErrorTests {
  static let invalidSpacings = [-1, -0.001, -Double.infinity, .infinity, .nan]

  static let spacingReaders = SpacingReader.readingViews.filter {
    if case .client = $0 { false } else { $0.fields.contains(.stackSpacing) }
  }

  private static let paddingAndIconReaders: [SpacingReader] = [
    .padding, .icon, .label, .symbolButton,
  ]
  static let otherViews = SpacingReader.viewsThatReadNothing + paddingAndIconReaders

  /// NaN is not equal to itself, so the error's value is compared by its bits.
  private func invalidStackSpacing(in view: some RemoteView) -> UInt64? {
    do {
      _ = try SpacingDocument.bytes(view)
      return nil
    } catch {
      guard case .invalidStackSpacing(let spacing) = error else { return nil }
      return spacing.bitPattern
    }
  }

  @Test(arguments: spacingReaders, invalidSpacings)
  func aViewThatReadsAnInvalidSpacingThrowsIt(reader: SpacingReader, spacing: Double) {
    let view = reader.view.environment(\.baseTheme.stackSpacing, spacing)

    #expect(invalidStackSpacing(in: view) == spacing.bitPattern)
  }

  @Test(arguments: otherViews, invalidSpacings)
  func aViewThatDoesNotReadItEncodes(reader: SpacingReader, spacing: Double) throws {
    let view = reader.view.environment(\.baseTheme.stackSpacing, spacing)

    #expect(try SpacingDocument.bytes(view) == SpacingDocument.bytes(reader.view))
  }

  @Test(arguments: invalidSpacings)
  func aNearerValidSpacingHidesAnInvalidOne(spacing: Double) throws {
    let row = SpacingReader.row.view
      .environment(\.baseTheme.stackSpacing, ExpectedSpacing.defaultValue(of: .stackSpacing))

    #expect(
      try SpacingDocument.bytes(row.environment(\.baseTheme.stackSpacing, spacing))
        == SpacingDocument.bytes(SpacingReader.row.view))
  }

  @Test func anInvalidSpacingOnAChildDoesNotStopItsRow() throws {
    let row = RemoteHStack {
      SpacingReader.square().environment(\.baseTheme.stackSpacing, -1)
      SpacingReader.square()
    }

    #expect(try SpacingDocument.bytes(row) == SpacingDocument.bytes(SpacingReader.row.view))
  }
}
