#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = WrapperScene

  /// Wrappers in a StateLayout and a FitBox, which choose what they show.
  extension NativeAppKitWrapperViewBehaviourTests {
    @Test(arguments: Scene.measureVersions, [true, false])
    func stateLayoutBranchesInBareWrappersSwitchAndReturn(
      measureVersion: Int, isOneWrapper: Bool
    ) async throws {
      let (first, second) = (Scene.box(Scene.first), Scene.box(Scene.second, .blue))
      let items =
        isOneWrapper
        ? [Scene.wrapped([first, second])]
        : [Scene.wrapped([first]), Scene.wrapped([second], wrapperID: Scene.secondWrapper)]
      let (write, back) = Scene.switchingState
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.state, [], items)], write: write, back: back,
          measureVersion: measureVersion))

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("state 0")
      try twins.both { try $0.press(component: Scene.toggle) }
      try await twins.settle()
      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.first) == nil)
      try twins.expectSame("state 1")
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("state 0 again")
    }

    @Test func aSecondPressDuringAFadeEndsAsWithAKeptWrapper() async throws {
      let (write, back) = Scene.switchingState
      let items = [Scene.wrapped([Scene.box(Scene.first), Scene.box(Scene.second, .blue)])]
      let twins = try WrapperTwins(
        Scene.document([Scene.parentNode(.state, [], items)], write: write, back: back))

      try twins.both { try $0.press(component: Scene.toggle) }
      #expect(twins.player.isFading)
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("settled")
    }

    /// What a FitBox shows: `first` 30 wide, `second` smaller, or neither.
    private struct FitBoxPicture: Equatable {
      static let first = FitBoxPicture(red: square(WrapperScene.childSide), blue: nil)
      static let second = FitBoxPicture(red: nil, blue: square(WrapperScene.childSide / 2))
      static let nothing = FitBoxPicture(red: nil, blue: nil)

      let red: CGRect?
      let blue: CGRect?
    }

    private func fitBoxPicture(_ player: WrapperPlayer) throws -> FitBoxPicture {
      let picture = try player.picture()
      return FitBoxPicture(red: picture.bounds(of: .red), blue: picture.bounds(of: .blue))
    }

    private func fitBoxDocument(
      first: WrapperItem, hidingWrites visibility: Int, measureVersion: Int
    ) -> WrapperDocument {
      let second = Scene.box(Scene.second, .blue, side: Scene.childSide / 2)
      return Scene.document(
        [Scene.parentNode(.fitBox, [], [Scene.wrapped([first, second])])],
        write: Scene.visibility(visibility), back: Scene.hiding.1, measureVersion: measureVersion)
    }

    /// Before compositional layout the first child that fits is shown whatever its
    /// own visibility is (`FitBoxLayout.java:331-352`); compositional layout skips a gone child and
    /// keeps the place of an invisible one (`:381-384`).
    @Test(
      arguments: Scene.measureVersions,
      [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
    func aFitBoxChoosesAsAndroidXWhenItsFirstChildIsHidden(
      measureVersion: Int, hiddenAs visibility: Int
    ) throws {
      let first = Scene.box(
        Scene.first, [.visibility(variable: WrapperVariables.firstVisibility)])
      let player = try WrapperPlayer(
        fitBoxDocument(first: first, hidingWrites: visibility, measureVersion: measureVersion))
      let isCompositional = measureVersion == NativeSwiftMeasureVersion.compositional
      let insteadOfAHidden: FitBoxPicture =
        visibility == NativeSwiftVisibility.gone ? .second : .nothing

      #expect(try fitBoxPicture(player) == .first)
      try player.press(component: Scene.toggle)
      #expect(try fitBoxPicture(player) == (isCompositional ? insteadOfAHidden : .first))
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .first)
    }

    @Test(arguments: Scene.measureVersions)
    func aFitBoxShowsTheSecondChildWhenTheFirstIsTooLarge(measureVersion: Int) throws {
      let tooLarge = Scene.box(
        Scene.first, .red, side: Scene.parentSide + Scene.childSide,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      let player = try WrapperPlayer(
        fitBoxDocument(
          first: tooLarge, hidingWrites: NativeSwiftVisibility.gone,
          measureVersion: measureVersion))

      #expect(try fitBoxPicture(player) == .second)
      try player.press(component: Scene.toggle)
      #expect(try fitBoxPicture(player) == .second)
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .second)
    }

    @Test(arguments: Scene.measureVersions)
    func aFitBoxWithAGoneCanvasThatDrawsNothingChoosesAsAndroidX(measureVersion: Int) throws {
      let canvas = WrapperItem.node(
        .canvas(draws: false), componentID: Scene.first,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      var document = fitBoxDocument(
        first: canvas, hidingWrites: NativeSwiftVisibility.gone, measureVersion: measureVersion)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let shown = try fitBoxPicture(WrapperPlayer(document))

      let isCompositional = measureVersion == NativeSwiftMeasureVersion.compositional
      #expect(try shown == fitBoxPicture(WrapperPlayer(document.withEveryWrapperKept)))
      withKnownIssue("a FitBox before compositional layout passes over a gone empty canvas") {
        #expect(shown == (isCompositional ? .second : .nothing))
      } when: {
        !isCompositional
      }
      #expect(shown == .second)
    }

    /// AndroidX drops the inner wrapper's visibility, so the child stays.
    @Test(arguments: Scene.measureVersions)
    func aFitBoxChildWithAWrapperThatHasAVisibilityStays(measureVersion: Int) throws {
      let visibility = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let inner = Scene.wrapped(
        [Scene.box(Scene.first)], [visibility], wrapperID: Scene.innerWrapper)
      let alternative = WrapperItem.node(.box, componentID: Scene.third, [], [inner])
      let player = try WrapperPlayer(
        fitBoxDocument(
          first: alternative, hidingWrites: NativeSwiftVisibility.gone,
          measureVersion: measureVersion))

      #expect(try fitBoxPicture(player) == .first)
      try player.press(component: Scene.toggle)
      let hidden = try fitBoxPicture(player)
      withKnownIssue("the player applies the operations of a wrapper") {
        #expect(hidden == .first)
      }
      #expect(hidden == .nothing)
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .first)
    }
  }
#endif
