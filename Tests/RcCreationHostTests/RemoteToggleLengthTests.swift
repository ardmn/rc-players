#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  import Testing

  typealias ThemeLengthPath = WritableKeyPath<RemoteAppleTheme, RemoteFloat> & Sendable

  /// The lengths of a switch, and where its parts stand by them in a row of 300 points.
  struct SwitchLengths: Sendable {
    var width: Double
    var height: Double
    var thumbWidth: Double  // lint-ok: set through a key path
    var thumbInset = 2.0
    var overhang = 2.0
    var titleSpacing = 8.0

    /// Measured in SwiftUI.
    static let iOS18 = SwitchLengths(width: 51, height: 31, thumbWidth: 27)
    static let iOS27 = SwitchLengths(width: 63, height: 28, thumbWidth: 37)

    private var trackStart: Double { SwitchPlayer.rowWidth + overhang - width }

    var titleWidth: Double { trackStart - titleSpacing }

    var track: PartFrame { PartFrame(x: trackStart, y: 0, width: width, height: height) }

    func thumb(isOn: Bool) -> PartFrame {
      let travel = width - 2 * thumbInset - thumbWidth
      return PartFrame(
        x: trackStart + thumbInset + (isOn ? travel : 0), y: thumbInset, width: thumbWidth,
        height: height - 2 * thumbInset)
    }
  }

  /// Each length of a switch that a client's theme sets, alone.
  @Suite struct RemoteToggleLengthTests {
    /// One length and a number for it that no theme of the library has.
    struct Change: Sendable, CustomTestStringConvertible {
      let testDescription: String
      let path: ThemeLengthPath
      let environmentPath: WritableKeyPath<RemoteEnvironmentValues, RemoteFloat> & Sendable
      let lengthsPath: WritableKeyPath<SwitchLengths, Double> & Sendable
      let number: Double

      static let all = [
        Change(
          testDescription: "width", path: \.toggleWidth,
          environmentPath: \.appleTheme.toggleWidth, lengthsPath: \.width, number: 80),
        Change(
          testDescription: "height", path: \.toggleHeight,
          environmentPath: \.appleTheme.toggleHeight, lengthsPath: \.height, number: 40),
        Change(
          testDescription: "thumb width", path: \.toggleThumbWidth,
          environmentPath: \.appleTheme.toggleThumbWidth, lengthsPath: \.thumbWidth,
          number: 20),
        Change(
          testDescription: "thumb inset", path: \.toggleThumbInset,
          environmentPath: \.appleTheme.toggleThumbInset, lengthsPath: \.thumbInset,
          number: 4),
        Change(
          testDescription: "overhang", path: \.toggleOverhang,
          environmentPath: \.appleTheme.toggleOverhang, lengthsPath: \.overhang, number: 0),
        Change(
          testDescription: "title spacing", path: \.toggleTitleSpacing,
          environmentPath: \.appleTheme.toggleTitleSpacing,
          lengthsPath: \.titleSpacing, number: 12),
      ]
    }

    private func theme(_ system: SwitchTheme) -> (RemoteAppleTheme, SwitchLengths) {
      system == .iOS27 ? (.iOS27, .iOS27) : (.iOS18, .iOS18)
    }

    @Test(arguments: Change.all, SwitchTheme.systems)
    func aChangedLengthMovesOnlyWhatItNames(change: Change, system: SwitchTheme) throws {
      var (theme, lengths) = theme(system)
      theme[keyPath: change.path] = RemoteFloat(change.number)
      lengths[keyPath: change.lengthsPath] = change.number

      for isOn in [true, false] {
        let shown = try SwitchPlayer {
          SwitchPlayer.toggle(isOn: isOn).appleTheme(theme)
        }.onlySwitch()

        #expect(shown.title.width == lengths.titleWidth)
        #expect(shown.track == lengths.track)
        #expect(shown.thumb == lengths.thumb(isOn: isOn))
      }
    }

    @Test(arguments: Change.all)
    func aLengthSetThroughTheEnvironmentIsTheThemes(change: Change) throws {
      var theme = RemoteAppleTheme.iOS27
      theme[keyPath: change.path] = RemoteFloat(change.number)

      let inEnvironment = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: true).environment(
          change.environmentPath, RemoteFloat(change.number)
        )
        .appleTheme(.iOS27)
      }.onlySwitch()
      let inTheme = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: true).appleTheme(theme)
      }.onlySwitch()

      #expect(inEnvironment.title == inTheme.title)
      #expect(inEnvironment.track == inTheme.track)
      #expect(inEnvironment.thumb == inTheme.thumb)
    }

    // MARK: A title spacing below the overhang

    /// The gap is the spacing less the overhang of 2 points, and never below 0.
    @Test(arguments: [(0.0, 249.0), (1, 249), (2, 249), (3, 248)])
    func aTitleSpacingBelowTheOverhangCountsAsTheOverhang(
      spacing: Double, titleWidth: Double
    ) throws {
      var theme = RemoteAppleTheme.iOS18
      theme.toggleTitleSpacing = RemoteFloat(spacing)

      let shown = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: true).appleTheme(theme)
      }.onlySwitch()

      #expect(shown.title.width == titleWidth)
      #expect(shown.track == MeasuredSwitch.iOS18.track)
    }

    // MARK: A thumb wider than its track

    private static let widerThanTheTrack = 80.0

    private var themeWithAWideThumb: RemoteAppleTheme {
      var theme = RemoteAppleTheme.iOS18
      theme.toggleThumbWidth = RemoteFloat(Self.widerThanTheTrack)
      return theme
    }

    @Test func aThumbWiderThanTheTrackBeginsAtItsInsetWhenOff() throws {
      let shown = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: false).appleTheme(themeWithAWideThumb)
      }.onlySwitch()

      #expect(shown.track == MeasuredSwitch.iOS18.track)
      #expect(shown.title.width == MeasuredSwitch.iOS18.titleWidth)
      #expect(shown.thumb.x == MeasuredSwitch.iOS18.thumbWhenOff.x)
    }

    @MainActor @Test(arguments: [true, false])
    func aThumbWiderThanTheTrackIsCutByIt(isOn: Bool) throws {
      let scale = 2
      let theme = themeWithAWideThumb
      let picture = try SwitchPicture(in: .none, isOn: isOn, scale: scale) {
        AnyRemoteView($0.environment(\.appleTheme.toggleThumbWidth, theme.toggleThumbWidth))
      }

      let thumb = try picture.boxes().thumb

      let trackStart =
        MeasuredSwitch.iOS18.track.x - SwitchPlayer.rowWidth + SwitchPicture.rowWidth
      let trackEnd = trackStart + MeasuredSwitch.iOS18.track.width
      let inset = MeasuredSwitch.iOS18.thumbWhenOff.x - MeasuredSwitch.iOS18.track.x
      // Off it begins at its inset; on, the gap before it would be below 0.
      let begin = trackStart + (isOn ? 0 : inset)
      let edge = 1.0  // A curve may take the neighbouring pixel.
      #expect(abs(thumb.x - begin * Double(scale)) <= edge)
      #expect(abs(thumb.maxX - trackEnd * Double(scale)) <= edge)
      #expect(thumb.height == MeasuredSwitch.iOS18.thumbWhenOff.height * Double(scale))
    }

    // MARK: Numbers that are no lengths

    private static let notLengths = [Double.nan, .infinity, -.infinity, -4]

    /// The error that encoding `view` ends with, or `nil` for a document.
    private func encodingError(of view: some RemoteView) -> String? {
      do {
        _ = try RemoteDocument(
          width: SwitchPlayer.documentWidth, height: SwitchPlayer.documentHeight
        ) { view }.encode()
        return nil
      } catch {
        return "\(error)"
      }
    }

    @Test(
      arguments: [\.toggleWidth, \.toggleHeight, \.toggleThumbWidth] as [ThemeLengthPath],
      notLengths)
    func aSizeThatIsNoLengthEndsAsItDoesInAFrame(path: ThemeLengthPath, number: Double) {
      var theme = RemoteAppleTheme.iOS18
      theme[keyPath: path] = RemoteFloat(number)

      let inASwitch = encodingError(of: SwitchPlayer.toggle(isOn: true).appleTheme(theme))

      #expect(inASwitch == encodingError(of: RemoteColor.red.frame(width: RemoteFloat(number))))
    }

    @Test(arguments: notLengths)
    func anOverhangThatIsNoLengthEndsAsItDoesInAnOffset(number: Double) {
      var theme = RemoteAppleTheme.iOS18
      theme.toggleOverhang = RemoteFloat(number)

      let inASwitch = encodingError(of: SwitchPlayer.toggle(isOn: true).appleTheme(theme))

      #expect(inASwitch == encodingError(of: RemoteColor.red.offset(x: RemoteFloat(number))))
    }
  }
#endif
