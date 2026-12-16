import RcCreation
import Testing

// Its own module: RcCreationHostTests conforms `RemoteInt` to a `VariableValue = Double` model.

/// A client model whose `VariableValue` defaults to `String`.
private protocol FormField {
  associatedtype VariableValue = String
}

extension RemoteInt: FormField {}

/// A client model with `VariableValue = String`, conformed to by `RemoteInt`, still compiles and
/// writes main's action.
@Suite struct StringFieldClientTests {
  /// The number the label shows.
  private static let labelNumber = 42

  /// A `String` setter writing `labelValue`, typed as the model's value.
  private static func label<Field: FormField>(_ field: Field, value labelValue: Field.VariableValue)
    -> RemoteAction
  {
    .set(RemoteVariable("label", default: ""), to: String(describing: labelValue))
  }

  @Test func aClientsStringVariableValueDefaultAppliesToRemoteInt() throws {
    let labelText = "\(Self.labelNumber)"
    let expected = RemoteAction.set(RemoteVariable("label", default: ""), to: labelText)

    let tap = Self.label(RemoteInt(Self.labelNumber), value: labelText)
    let document = try RemoteDocument(width: 100, height: 100) {
      RemoteColor.blue.onTapGesture(tap)
    }.encodedData()

    #expect(tap == expected)
    #expect(
      try document
        == RemoteDocument(width: 100, height: 100) { RemoteColor.blue.onTapGesture(expected) }
        .encodedData())
  }
}
