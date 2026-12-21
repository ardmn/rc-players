import Foundation
import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
@_spi(RemoteComposeController) import RcNativePlayerTestDocuments
import Testing

/// `PlayedDocument` plays a document as a person would: it taps only what is visible.
@Suite struct PlayedDocumentTests {
  private static let hostBool = "B"

  /// Any value but the counter's default 0, so a tap that happened would show as a write.
  private static let buttonWrittenValue = 4

  private static let tapCountName = "hiddenButtonTapCount"

  private static let buttonLabel = "Hidden button"

  private static func document(containerVisibility: RemoteVisibility) throws -> Data {
    let tapCount = RemoteVariable(tapCountName, default: 0)
    let document = try RemoteDocument(width: 360, height: 200) {
      RemoteVStack {
        RemoteButton(
          buttonLabel,
          action: RemoteBinding(tapCount).set(to: RemoteInt(buttonWrittenValue)))
      }.visibility(containerVisibility)
    }.encode()
    return Data(document)
  }

  @Test func playedJourneySkipsAnInvisibleContainer() throws {
    let document = try Self.document(containerVisibility: .invisible)

    let writes = try PlayedDocument.writtenValues(of: document, hostBool: Self.hostBool)
    let observations = try PlayedDocument.observations(of: document, hostBool: Self.hostBool)

    #expect(writes[Self.tapCountName] == nil)
    #expect(!observations.joined().contains(Self.buttonLabel))
  }

  @Test func playedJourneyTapsAVisibleButtonWritingTheSameCounter() throws {
    let document = try Self.document(containerVisibility: .visible)

    let writes = try PlayedDocument.writtenValues(of: document, hostBool: Self.hostBool)

    #expect(writes[Self.tapCountName] == .integer(Self.buttonWrittenValue))
  }

  @Test func playedJourneySkipsAButtonThatAnEarlierTapHid() throws {
    let siblingShown = RemoteVariable("siblingShown", default: RemoteVisibility.visible)
    let tapCount = RemoteVariable(Self.tapCountName, default: 0)
    let document = try RemoteDocument(width: 360, height: 200) {
      RemoteVStack {
        RemoteButton("Hides the next button", action: .set(siblingShown, to: .gone))
        RemoteButton(
          Self.buttonLabel,
          action: RemoteBinding(tapCount).set(to: RemoteInt(Self.buttonWrittenValue))
        ).visibility(siblingShown)
      }
    }.encodedData()

    let writes = try PlayedDocument.writtenValues(of: document, hostBool: Self.hostBool)

    #expect(writes[Self.tapCountName] == nil)
  }
}
