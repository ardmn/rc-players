#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  /// What an author puts on a switch: a frame, a background, a tap.
  @Suite struct RemoteToggleOutsideTests {
    /// The version that takes a weighted row's parent's width, and the one that does not.
    static let measureVersions = [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ]

    /// The tracks' ends in the document.
    private func tracks(
      _ version: Int, @RemoteViewBuilder content: () -> some RemoteView
    ) throws -> [[Double]] {
      let player = try SwitchPlayer(
        documentWidth: SwitchPlayer.documentWidth, measureVersion: version, content: content)
      return try player.switches().map { shown in
        let track = shown.track.moved(byX: shown.row.x)
        return [track.x, track.maxX]
      }
    }

    private var toggle: RemoteToggle { SwitchPlayer.toggle(isOn: true) }

    @Test(arguments: measureVersions)
    func aFrameSetsTheWidthOfASwitch(version: Int) throws {
      let shown = try tracks(version) { toggle.frame(width: 300) }

      #expect(shown == [[251, 302]])  // lint-ok: AndroidX places
    }

    @Test(arguments: measureVersions)
    func twoFramedSwitchesStandSideBySide(version: Int) throws {
      let shown = try tracks(version) {
        RemoteHStack(spacing: 4) {
          toggle.frame(width: 150)
          toggle.frame(width: 150)
        }
      }

      #expect(shown == [[101, 152], [255, 306]])  // lint-ok: AndroidX places
    }

    @Test(arguments: measureVersions)
    func aViewBesideAFramedSwitchKeepsItsPlace(version: Int) throws {
      let player = try SwitchPlayer(
        documentWidth: SwitchPlayer.documentWidth, measureVersion: version
      ) {
        RemoteHStack(spacing: 4) {
          toggle.frame(width: 200)
          RemoteText("x")
        }
      }

      let shown = try player.onlySwitch()
      let beside = try player.frame { $0.text?.value == "x" }

      #expect(shown.track.moved(byX: shown.row.x).maxX == 202)  // lint-ok: AndroidX places
      #expect(beside.x == 204)  // lint-ok: AndroidX places
    }

    @Test(arguments: measureVersions)
    func aFrameHoldsInAList(version: Int) throws {
      let shown = try tracks(version) {
        RemoteList { RemoteSection { toggle.frame(width: 200) } }
      }

      #expect(shown == [[183, 234]])  // lint-ok: AndroidX places
    }

    /// The places are AndroidX's, in both versions.
    @Test(arguments: measureVersions)
    func aPaddingStandsAroundAFramedSwitch(version: Int) throws {
      let bothPaddings = 32.0
      let shown = try tracks(version) {
        toggle.frame(width: 268).padding(.horizontal, 16)  // lint-ok: given
      }

      let track = try #require(shown.first)
      #expect(shown.count == 1 && track[1] - track[0] == 51)  // lint-ok: the track of iOS 18
      #expect((0...bothPaddings).contains(235 - track[0]))  // lint-ok: AndroidX place
      withKnownIssue("Under version 4 our layout takes the padding out of the frame's width") {
        #expect(shown == [[235, 286]])  // lint-ok: AndroidX places
      } when: {
        version == NativeSwiftMeasureVersion.enforceConstraints
      }
    }

    @Test(arguments: measureVersions)
    func aBackgroundIsAsWideAsTheFrame(version: Int) throws {
      let player = try SwitchPlayer(
        documentWidth: SwitchPlayer.documentWidth, measureVersion: version
      ) {
        toggle.frame(width: 300).background(Paint.blue.remote)
      }
      let blue: UInt32 = 0xFF00_00FF  // lint-ok: opaque blue

      let background = try player.frame { $0.backgroundARGB.map { UInt32($0) } == blue }

      #expect([background.x, background.maxX] == [0, 300])  // lint-ok: given
    }

    /// A version 4 player of AndroidX gives a weighted row its parent's width, not its frame's.
    @Test func aFrameOfASwitchStandsOnABox() throws {
      let width: Float = 300
      let player = try SwitchPlayer(documentWidth: SwitchPlayer.documentWidth) {
        toggle.frame(width: RemoteFloat(width))
      }

      let framed = try player.node { $0.widthValue == width }

      #expect(framed.componentKind == "BoxLayout")
    }

    // MARK: A tap of its own

    enum Outside: CaseIterable, Sendable {
      case button, tapGesture

      @RemoteViewBuilder func around(
        _ view: some RemoteView, running action: RemoteAction
      ) -> some RemoteView {
        switch self {
        case .button: RemoteButton(action: action) { view }
        case .tapGesture: view.onTapGesture(action)
        }
      }
    }

    /// A switch that is on, over an empty part of what stands around it; a red box under both shows
    /// that the outer action ran.
    @MainActor private func player(_ outside: Outside) throws -> LivePlayer {
      let ran = RemoteVariable("ran", default: false)
      return try LivePlayer {
        RemoteVStack {
          outside.around(
            toggle
              .environment(\.appleTheme.toggleOn, Paint.green.remote)
              .environment(\.appleTheme.toggleOff, Paint.blue.remote)
              .padding(.bottom, RemoteFloat(Self.emptyPart)),
            running: .set(ran, to: true))
          Paint.red.remote.frame(width: 20, height: 20).visible(if: RemoteBool(ran))
        }
      }
    }

    private static let emptyPart = 40.0
    private static let pointOfTheSwitch = CGPoint(x: 100, y: 15)
    private static let pointBelowTheSwitch = CGPoint(x: 100, y: 50)

    @MainActor @Test(arguments: Outside.allCases)
    func aPressOnASwitchRunsOnlyTheSwitchsAction(outside: Outside) throws {
      let player = try player(outside)
      defer { player.close() }

      try player.click(at: Self.pointOfTheSwitch)

      let picture = try player.picture()
      #expect(picture.bounds(of: .blue) != nil && picture.bounds(of: .green) == nil)
      #expect(picture.bounds(of: .red) == nil)
    }

    @MainActor @Test(arguments: Outside.allCases)
    func aPressBesideASwitchRunsTheOuterAction(outside: Outside) throws {
      let player = try player(outside)
      defer { player.close() }

      try player.click(at: Self.pointBelowTheSwitch)

      let picture = try player.picture()
      #expect(picture.bounds(of: .green) != nil && picture.bounds(of: .blue) == nil)
      #expect(picture.bounds(of: .red) != nil)
    }
  }
#endif
