#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// An input nobody edits draws as its START/TOP `BoxLayout` and children, as AndroidX paints it:
  /// <https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java#396>.
  @MainActor @Suite struct NativeAppKitTextInputLayoutTests {
    private typealias Op = NativeSwiftWireOpcode
    private static let containerID = NativeTestDocuments.labelContainerID
    private static let noAnimation = -1

    private static func plainInput(_ wire: NativeTestWire) {
      wire.u8(Op.layoutTextInput).int(containerID).int(noAnimation)
        .int(NativeTestDocuments.labelDocumentLabelStringID).u16(1)
        .u8(NativeSwiftTextInputAttribute.inputFlags.rawValue)
        .int(NativeSwiftTextInputAttribute.Flag.singleLine.rawValue)
    }

    private static func topStartBox(_ wire: NativeTestWire) {
      wire.u8(Op.layoutBox).int(containerID).int(noAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }

    private static func png(_ data: Data) throws -> Data {
      try NativeAppKitWindowController.renderPNG(data: data)
    }

    @Test func aPlainInputDrawsAsATopStartBoxAroundTheSameText() throws {
      let input = try Self.png(NativeTestDocuments.labelInside(Self.plainInput))
      let box = try Self.png(NativeTestDocuments.labelInside(Self.topStartBox))
      let emptyInput = try Self.png(NativeTestDocuments.labelInside(text: "", Self.plainInput))

      #expect(input == box)
      #expect(input != emptyInput)
    }

    /// The size of the 10×5 box `-7` that AndroidX-written `fixture` places in an input, as
    /// AndroidX lays it out; `compute-input.rc` widens it to 36 by a `LayoutComputeOperation`.
    /// Written by AndroidX at eea249910d72 (`RcNativePlayerCoreTests/Fixtures/text-input-androidx-fixtures.java.txt`).
    @Test(arguments: [("compute-input.rc", 36.0), ("compute-off.rc", 10.0)])
    func aChildsLayoutComputeSizesItUnderTheInputAsInAndroidX(
      fixture: String, androidXWidth: Double
    ) throws {
      let childID = -7
      let androidXHeight = 5.0

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeTestFixtures.data(fixture), executionLimits: .init())

      let child = try #require(frame.tree.first { $0["id"] as? Int == childID })
      #expect(child["width"] as? Double == androidXWidth)
      #expect(child["height"] as? Double == androidXHeight)
    }

    @Test func theCaptureNamesTheInputAsAndroidXDoes() throws {
      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeTestDocuments.labelInside(Self.plainInput), executionLimits: .init())

      let present = try #require(frame.records["ops_present"] as? [String])
      #expect(present.contains("TextInputLayout"))
      #expect(present.contains("LayoutTextInput"))
      #expect(
        frame.tree.contains {
          $0["id"] as? Int == Self.containerID && $0["kind"] as? String == "TextInputLayout"
        })
    }
  }
#endif
