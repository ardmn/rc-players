#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The macOS input view's editors follow the document's value by code units, as Kotlin's
  /// `String.equals` compares it.
  @MainActor @Suite struct NativeAppKitInputTextTests {
    private func textInput(value: String) -> NativeSwiftCustomSnapshot {
      NativeSwiftCustomSnapshot(
        config: NativeSwiftInput.text,
        properties: [
          NativeSwiftCustomPropertySnapshot(
            id: NativeSwiftInput.value, dataType: NativeSwiftCustomPropertyType.stringProperty,
            floatValue: 0, integerValue: 0, textValue: value)
        ])
    }

    @Test func aValueInAnotherUnicodeFormReplacesTheShownText() throws {
      let decomposed = UnicodeTestStrings.decomposedEAcute
      let view = NativeMacInputView(
        componentID: 1, snapshot: textInput(value: UnicodeTestStrings.composedEAcute))
      view.refresh()
      let fields = view.arrangedSubviews.compactMap { $0 as? NSTextField }
      let textViews = view.arrangedSubviews.compactMap {
        ($0 as? NSScrollView)?.documentView as? NSTextView
      }
      let field = try #require(fields.first { $0.isEditable })
      let multiline = try #require(textViews.first)

      view.update(textInput(value: decomposed))

      #expect(field.stringValue.utf8.elementsEqual(decomposed.utf8))
      #expect(multiline.string.utf8.elementsEqual(decomposed.utf8))
    }
  }
#endif
