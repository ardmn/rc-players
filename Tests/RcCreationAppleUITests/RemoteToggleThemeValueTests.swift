import RcCreation
import RcCreationAppleUI
import Testing

extension ToggleLength {
  var path: WritableKeyPath<RemoteAppleTheme, RemoteFloat> & Sendable {
    switch self {
    case .toggleWidth: \.toggleWidth
    case .toggleHeight: \.toggleHeight
    case .toggleThumbWidth: \.toggleThumbWidth
    case .toggleThumbInset: \.toggleThumbInset
    case .toggleOverhang: \.toggleOverhang
    case .toggleTitleSpacing: \.toggleTitleSpacing
    }
  }

  func amount(in theme: RemoteAppleTheme) -> Double? {
    theme[keyPath: path].constant.map { Double($0) }
  }
}

/// The lengths of a switch as values of a theme.
@Suite struct RemoteToggleThemeValueTests {
  /// A length no theme of the library has.
  private static let clientsLength = 24.5
  private static let otherClientsLength = 12.25

  @Test(arguments: ToggleLength.allCases)
  func theThemeOfIOS18HasSwiftUIsLength(length: ToggleLength) {
    #expect(length.amount(in: .iOS18) == length.iOS18)
  }

  @Test(arguments: ToggleLength.allCases)
  func theThemeOfIOS27HasSwiftUIsLength(length: ToggleLength) {
    #expect(length.amount(in: .iOS27) == length.iOS27)
  }

  @Test(arguments: ToggleLength.allCases)
  func vibrantHasTheLengthOfIOS18(length: ToggleLength) {
    #expect(length.amount(in: .vibrant) == length.iOS18)
  }

  @Test(arguments: ToggleLength.allCases, [SystemTheme.iOS18, .iOS27])
  func aChangedCopyKeepsItsOtherLengths(length: ToggleLength, system: SystemTheme) {
    var changed = system.theme
    changed[keyPath: length.path] = RemoteFloat(Self.clientsLength)

    for other in ToggleLength.allCases {
      let expected = other == length ? Self.clientsLength : other.amount(in: system.theme)
      #expect(other.amount(in: changed) == expected, "\(other)")
    }
  }

  @Test(arguments: ToggleLength.allCases, [SystemTheme.iOS18, .iOS27])
  func aChangeOfACopyDoesNotReachTheThemeOfTheLibrary(length: ToggleLength, system: SystemTheme) {
    let before = length.amount(in: system.theme)
    var changed = system.theme

    changed[keyPath: length.path] = RemoteFloat(Self.clientsLength)

    #expect(length.amount(in: system.theme) == before)
  }

  @Test(arguments: ToggleLength.allCases)
  func aChangeOfACopysCopyDoesNotReachTheFirst(length: ToggleLength) {
    var first = RemoteAppleTheme.iOS27
    first[keyPath: length.path] = RemoteFloat(Self.clientsLength)
    var second = first

    second[keyPath: length.path] = RemoteFloat(Self.otherClientsLength)

    #expect(length.amount(in: first) == Self.clientsLength)
    #expect(length.amount(in: second) == Self.otherClientsLength)
  }

  @Test func aChangedLengthKeepsTheThemesColours() throws {
    var wide = RemoteAppleTheme.iOS27
    wide.toggleWidth = RemoteFloat(Self.clientsLength)

    for (changed, system) in zip(
      ThemeWalk.values(of: wide), ThemeWalk.values(of: RemoteAppleTheme.iOS27))
    {
      #expect(changed.color == system.color, "\(changed.name)")
    }
  }

  /// A theme may hold its lengths only once one of them is set.
  @Test func theWalkOverAThemeFindsEveryLengthOfASwitch() {
    var theme = RemoteAppleTheme.iOS18
    theme.toggleWidth = RemoteFloat(Self.clientsLength)

    let names = Set(ThemeWalk.values(of: theme).map(\.name))

    #expect(names.isSuperset(of: ToggleLength.names))
  }
}
