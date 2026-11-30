#if canImport(UIKit)
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// The UIKit input view's editors follow the document's value by code units, as Kotlin's
  /// `String.equals` compares it.
  @MainActor @Suite struct NativeInputUnicodeFormTests {
    /// A writable single-line text input whose value is `value`.
    private func textInput(value: String) -> RemoteComposeNativeCustomComponent {
      func string(_ id: Int, _ text: String) -> RemoteComposeNativeCustomProperty {
        .init(
          id: id, dataType: NativeSwiftCustomPropertyType.stringProperty, floatValue: 0,
          integerValue: 0, textValue: text)
      }
      return RemoteComposeNativeCustomComponent(
        config: NativeSwiftInput.text, componentID: 1,
        properties: [string(NativeSwiftInput.key, "message"), string(NativeSwiftInput.value, value)],
        returnValue: { _, _ in })
    }

    /// A component's view is updated only when its properties compare unequal.
    @Test func aPropertyWhoseTextChangesOnlyItsUnicodeFormIsAChange() {
      func text(_ value: String) -> RemoteComposeNativeCustomProperty {
        .init(
          id: NativeSwiftInput.value, dataType: NativeSwiftCustomPropertyType.stringProperty,
          floatValue: 0, integerValue: 0, textValue: value)
      }

      #expect(text(UnicodeTestStrings.composedEAcute) != text(UnicodeTestStrings.decomposedEAcute))
      #expect(text(UnicodeTestStrings.decomposedEAcute) == text(UnicodeTestStrings.decomposedEAcute))
    }

    @Test func aValueInAnotherUnicodeFormReplacesTheShownText() throws {
      let decomposed = UnicodeTestStrings.decomposedEAcute
      let view = NativeInputView(
        component: textInput(value: UnicodeTestStrings.composedEAcute),
        drafts: NativeSwiftInputDrafts(), editable: true, onChange: { _, _ in },
        onSubmit: { _, _ in })
      let field = try #require(view.arrangedSubviews.compactMap { $0 as? UITextField }.first)
      let multiline = try #require(view.arrangedSubviews.compactMap { $0 as? UITextView }.first)

      view.update(textInput(value: decomposed))

      #expect(field.text?.utf8.elementsEqual(decomposed.utf8) == true)
      #expect(multiline.text.utf8.elementsEqual(decomposed.utf8))
    }
  }
#endif
