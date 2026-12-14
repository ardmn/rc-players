#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit player shows a plain single-line `TextInputLayout` as AndroidX paints one that is
  /// not being edited: the `BoxLayout` it extends, at START/TOP, drawing its children
  /// (`TextInputLayout.paintingComponent`,
  /// <https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java#396>).
  @MainActor @Suite struct NativeAppKitTextInputLayoutTests {
    private typealias Op = NativeSwiftWireOpcode
    private static let containerID = NativeTestDocuments.labelContainerID
    private static let noAnimation = -1

    private static func plainInput(_ wire: NativeTestWire) {
      wire.u8(Op.layoutTextInput).int(containerID).int(noAnimation)
        .int(NativeTestDocuments.labelDocumentLabelStringID).u16(1)
        .u8(NativeSwiftTextInputAttribute.inputFlags.rawValue)
        .int(NativeSwiftTextInputAttribute.Flag.singleLine)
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
