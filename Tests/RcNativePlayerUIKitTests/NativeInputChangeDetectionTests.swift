#if canImport(UIKit)
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Which property changes reach the UIKit input view: text by code units, as Kotlin's
  /// `String.equals` compares it, and floats NaN-stably.
  @MainActor @Suite struct NativeInputChangeDetectionTests {
    /// Any id and key: the view reads only the value.
    private static let inputComponentID = 1
    private static let inputKey = "message"

    private func stringProperty(_ id: Int, _ text: String) -> RemoteComposeNativeCustomProperty {
      .init(
        id: id, dataType: NativeSwiftCustomPropertyType.stringProperty, floatValue: 0,
        integerValue: 0, textValue: text)
    }

    /// A writable single-line text input whose value is `value`.
    private func textInput(value: String) -> RemoteComposeNativeCustomComponent {
      RemoteComposeNativeCustomComponent(
        config: NativeSwiftInput.text, componentID: Self.inputComponentID,
        properties: [
          stringProperty(NativeSwiftInput.key, Self.inputKey),
          stringProperty(NativeSwiftInput.value, value),
        ],
        returnValue: { _, _ in })
    }

    /// A component's view is updated only when its properties compare unequal.
    @Test func aPropertyWhoseTextChangesOnlyItsUnicodeFormIsAChange() {
      func valueProperty(_ text: String) -> RemoteComposeNativeCustomProperty {
        stringProperty(NativeSwiftInput.value, text)
      }

      let composed = valueProperty(UnicodeTestStrings.composedEAcute)
      let decomposed = valueProperty(UnicodeTestStrings.decomposedEAcute)

      #expect(composed != decomposed)
      #expect(decomposed == valueProperty(UnicodeTestStrings.decomposedEAcute))
    }

    /// An unchanged NaN float property is no change, or the view would update every frame.
    @Test func aPropertyHoldingTheSameNaNIsNoChange() {
      func floatProperty(_ number: Float) -> RemoteComposeNativeCustomProperty {
        .init(
          id: NativeSwiftInput.value, dataType: NativeSwiftCustomPropertyType.floatProperty,
          floatValue: number, integerValue: 0, textValue: nil)
      }

      #expect(floatProperty(.nan) == floatProperty(.nan))
      #expect(floatProperty(0) != floatProperty(1))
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
