import Foundation
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// `CoreDocument.performClick(id, metadata)` (CoreDocument.java:1843-1866 at 4cd983e99fe1): the
/// host is told the area's id and its metadata, once, whatever lies under the area's centre.
@Suite struct NativeSwiftPerformClickTests {
  static let documentSide = 100
  /// Two click areas share this id, overlapping, each with its own description and metadata.
  /// AndroidX keeps both: `ClickAreaRepresentation.equals` compares them (CoreDocument.java:1146).
  static let sharedAreaID = 7
  static let areas = [
    (labelID: 11, label: "Door", metadataID: 12, metadata: "open://door"),
    (labelID: 13, label: "Window", metadataID: 14, metadata: "open://window"),
  ]
  static let areaSide: Float = 10
  static let unknownAreaID = 99

  static func twoOverlappingAreasSharingAnID() -> Data {
    let output = Writer()
    output.header(width: documentSide, height: documentSide)
    for area in areas {
      output.text(id: area.labelID, area.label)
      output.text(id: area.metadataID, area.metadata)
      output.u8(NativeSwiftWireOpcode.clickArea).int(sharedAreaID).int(area.labelID)
        .float(0).float(0).float(areaSide).float(areaSide).int(area.metadataID)
    }
    output.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    output.u8(NativeSwiftWireOpcode.containerEnd)
    return output.data
  }

  @Test(arguments: [
    (
      areaID: sharedAreaID, occurrence: 0,
      expected: [NativeSwiftEvent.actionWithMetadata(id: sharedAreaID, metadata: areas[0].metadata)]
    ),
    (
      areaID: sharedAreaID, occurrence: 1,
      expected: [.actionWithMetadata(id: sharedAreaID, metadata: areas[1].metadata)]
    ),
    (areaID: sharedAreaID, occurrence: 2, expected: []),
    (areaID: sharedAreaID, occurrence: -1, expected: []),
    (areaID: unknownAreaID, occurrence: 0, expected: []),
  ])
  func performClickReportsTheActivatedAreaOnce(
    areaID: Int, occurrence: Int, expected: [NativeSwiftEvent]
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.twoOverlappingAreasSharingAnID())
    _ = try session.snapshot()

    let events = session.performClick(areaID: areaID, occurrence: occurrence)

    #expect(events == expected)
  }
}
