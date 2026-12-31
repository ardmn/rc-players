import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// A stack spacing no row can have stops the document where a view reads it, and only there.
@Suite struct RemoteThemeSpacingErrorTests {
  static let negativeOrNotFiniteSpacings = [-1, -0.125, -Double.infinity, .infinity, .nan]

  static let spacingReaders = SpacingReader.readingViews.filter {
    if case .client = $0 { false } else { $0.fields.contains(.stackSpacing) }
  }

  private static let paddingAndIconReaders: [SpacingReader] = [
    .padding, .icon, .label, .symbolButton,
  ]
  static let otherViews = SpacingReader.viewsThatReadNothing + paddingAndIconReaders

  /// NaN is not equal to itself, so the error's value is compared by its bits.
  private func spacingThrown(by view: some RemoteView) -> UInt64? {
    do {
      _ = try SpacingDocument.bytes(view)
      return nil
    } catch {
      guard case .invalidStackSpacing(let spacing) = error else { return nil }
      return spacing.bitPattern
    }
  }

  @Test(arguments: spacingReaders, negativeOrNotFiniteSpacings)
  func aViewThatReadsSuchASpacingThrowsIt(reader: SpacingReader, spacing: Double) {
    let view = reader.view.environment(\.baseTheme.stackSpacing, RemoteFloat(spacing))

    #expect(spacingThrown(by: view) == spacing.bitPattern)
  }

  @Test(arguments: otherViews, negativeOrNotFiniteSpacings)
  func aViewThatDoesNotReadItEncodes(reader: SpacingReader, spacing: Double) throws {
    let view = reader.view.environment(\.baseTheme.stackSpacing, RemoteFloat(spacing))

    #expect(try SpacingDocument.bytes(view) == SpacingDocument.bytes(reader.view))
  }

  @Test(arguments: negativeOrNotFiniteSpacings)
  func aNearerSpacingOf8HidesSuchAnOuterOne(spacing: Double) throws {
    let row = SpacingReader.row.view
      .environment(\.baseTheme.stackSpacing, 8)

    #expect(
      try SpacingDocument.bytes(row.environment(\.baseTheme.stackSpacing, RemoteFloat(spacing)))
        == SpacingDocument.bytes(SpacingReader.row.view))
  }

  @Test func aNegativeSpacingOnAChildDoesNotStopItsRow() throws {
    let row = RemoteHStack {
      SpacingReader.square().environment(\.baseTheme.stackSpacing, -1)
      SpacingReader.square()
    }

    #expect(try SpacingDocument.bytes(row) == SpacingDocument.bytes(SpacingReader.row.view))
  }

  /// The size of a canvas is known to its own drawing only. A row reads its spacing after each
  /// child, so also right after a canvas that has drawn with its size.
  @Test(arguments: [true, false])
  func theSizeOfACanvasIsNoSpacing(theCanvasIsFirst: Bool) throws {
    let width = try #require(try Self.widthReadInACanvas())
    let canvas = RemoteCanvas { context, size in
      context.fill(.circle(center: size.center, radius: 5), with: .red)
    }
    .frame(width: 47, height: 20)
    let row = RemoteHStack {
      if theCanvasIsFirst { canvas }
      SpacingReader.square()
      if !theCanvasIsFirst { canvas }
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) {
      try SpacingDocument.bytes(row.environment(\.baseTheme.stackSpacing, width))
    }
  }

  private static func widthReadInACanvas() throws -> RemoteFloat? {
    var width: RemoteFloat?
    _ = try SpacingDocument.bytes(
      RemoteCanvas { context, size in
        width = size.width
        context.fill(.circle(center: size.center, radius: 5), with: .red)
      })
    return width
  }
}
