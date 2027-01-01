import RcCreation
import Testing

@Suite struct RemoteBaseThemeTests {
  @Test(arguments: [RemoteColor.primary, .secondary, .tertiary, .quaternary, .red])
  func aThemeMadeWithALabelIsTheThemeThatIsGivenIt(label: RemoteColor) {
    let made = RemoteBaseTheme(label: label, accent: .blue)
    var changed = RemoteBaseTheme(accent: .blue)
    changed.label = label

    #expect(made.label == changed.label)
  }
}
