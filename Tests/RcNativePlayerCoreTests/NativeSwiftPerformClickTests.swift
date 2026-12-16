import Foundation
import Testing

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// `CoreDocument.performClick(id, metadata)` (CoreDocument.java:1843-1866 at 4cd983e99fe1): the
/// first area with the id is reported with its own metadata, once; with no such area the id is
/// reported with the given metadata, then a component with that id is clicked.
@Suite struct NativeSwiftPerformClickTests {
  static let documentSide = 100
  /// Two click areas share this id, at different places.
  static let sharedAreaID = 7
  static let areaMetadataID = 10
  static let areaMetadata = "open://door"
  static let areaLabelID = 11
  static let areaSide: Float = 10
  static let areaLefts: [Float] = [0, 50]
  /// A clickable component, with no click area of its id.
  static let clickableComponentID = 3
  /// The host action the component's click runs.
  static let componentHostActionID = 4
  static let unknownID = 99
  /// The metadata the caller passes: the one the activated element showed last.
  static let elementMetadata = "gone"

  static func twoAreasAndAClickableComponent() -> Data {
    let output = Writer()
    output.header(width: documentSide, height: documentSide)
    output.text(id: areaMetadataID, areaMetadata)
    output.text(id: areaLabelID, "Door")
    for left in areaLefts {
      output.u8(NativeSwiftWireOpcode.clickArea).int(sharedAreaID).int(areaLabelID)
        .float(left).float(0).float(left + areaSide).float(areaSide).int(areaMetadataID)
    }
    output.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    output.u8(NativeSwiftWireOpcode.layoutContent).int(clickableComponentID)
    output.u8(NativeSwiftWireOpcode.modifierClick)
    output.u8(NativeSwiftWireOpcode.hostAction).int(componentHostActionID)
    // Closes the click modifier, the content and the root.
    for _ in 0..<3 { output.u8(NativeSwiftWireOpcode.containerEnd) }
    return output.data
  }

  @Test(arguments: [
    (
      areaID: sharedAreaID,
      expected: [NativeSwiftEvent.actionWithMetadata(id: sharedAreaID, metadata: areaMetadata)]
    ),
    (
      areaID: clickableComponentID,
      expected: [
        .actionWithMetadata(id: clickableComponentID, metadata: elementMetadata),
        .action(id: componentHostActionID),
      ]
    ),
    (areaID: unknownID, expected: [.actionWithMetadata(id: unknownID, metadata: elementMetadata)]),
  ])
  func performClickReportsTheAreaIDOnceOrClicksTheComponent(
    areaID: Int, expected: [NativeSwiftEvent]
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.twoAreasAndAClickableComponent())
    _ = try session.snapshot()

    let events = try session.performClick(
      areaID: areaID, metadata: Self.elementMetadata, timeSeconds: 0)

    #expect(events == expected)
  }
}
