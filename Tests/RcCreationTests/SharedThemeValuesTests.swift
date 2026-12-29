import Testing

@testable import RcCreation

@Suite struct SharedThemeValuesTests {
  /// A view's environment is copied often and a theme is changed value by value, so only the first
  /// change of a copy may allocate.
  @Test func aCopyOfAThemeTakesItsOwnValuesOnce() {
    let theme = SharedThemeValues([1, 2])
    var copy = theme

    copy.values[0] = 3
    let ownStorage = ObjectIdentifier(copy.storage)
    copy.values[1] = 4

    #expect(ObjectIdentifier(copy.storage) == ownStorage)
    #expect(copy.values == [3, 4])
    #expect(theme.values == [1, 2])
  }
}
