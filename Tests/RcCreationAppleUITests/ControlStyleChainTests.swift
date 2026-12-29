import RcCreation
import RcCreationAppleUI
import Testing

/// Which styles draw a control that stands in several: the document is the one of the same views
/// written without a style.
@Suite struct ControlStyleChainTests {
  /// Paddings no two sums of which are equal, from the nearest style outwards.
  private static let (near, middle, far) = (1.0, 2.0, 4.0)

  private func expect(
    _ kind: ControlKind, in layers: [ControlStyleLayer], hasPaddings paddings: [Double],
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let control = kind.control(label: controlTitle)

    let styled = try screenBytes { kind.set(layers, on: control) }

    let written = try screenBytes { kind.builtIn(label: controlTitle, paddings: paddings) }
    #expect(styled == written, sourceLocation: sourceLocation)
  }

  @Test(arguments: ControlKind.allCases)
  func aControlWithoutAStyleHasItsBuiltInLook(kind: ControlKind) throws {
    try expect(kind, in: [], hasPaddings: [])
  }

  /// SwiftUI: a toggle of 31 points in styles of 10 and 100 is 251 wide.
  @Test(arguments: ControlKind.allCases)
  func aStyleDrawsTheControlAsTheStyleAroundDoes(kind: ControlKind) throws {
    try expect(kind, in: [.around(10), .around(100)], hasPaddings: [100, 10])
  }

  /// SwiftUI: 43 wide with styles of 1, 2 and 3.
  @Test(arguments: ControlKind.allCases)
  func everyStyleOfAChainOfThreeIsDrawn(kind: ControlKind) throws {
    try expect(kind, in: [.around(1), .around(2), .around(3)], hasPaddings: [3, 2, 1])
  }

  /// SwiftUI: 35 wide with the same style of 1 twice.
  @Test(arguments: ControlKind.allCases)
  func theSameStyleSetTwiceIsDrawnTwice(kind: ControlKind) throws {
    try expect(kind, in: [.around(1), .around(1)], hasPaddings: [1, 1])
  }

  /// SwiftUI: 251 wide, as with the configuration itself.
  @Test func aNewControlInAStyleIsDrawnByTheStyleAround() throws {
    struct NewDialStyle: RemoteStyle {
      let limit: DrawingLimit

      @RemoteViewBuilder func makeBody(configuration: DialConfiguration) -> some RemoteView {
        if limit.allowsAnotherDrawing() { Dial { configuration.label }.padding(10) }
      }
    }
    let dial = Dial { controlTitle }.controlStyle(NewDialStyle(limit: DrawingLimit()))

    let styled = try screenBytes { ControlKind.dial.set([.around(100)], on: dial) }

    let written = try screenBytes { controlTitle.background(.red).padding(100).padding(10) }
    #expect(styled == written)
  }

  /// SwiftUI: 31 wide, the toggle alone.
  @Test(
    arguments: ControlKind.allCases,
    [[ControlStyleLayer.around(far)], [.around(middle), .around(far)]])
  func automaticIsTheBuiltInLookInsideOtherStyles(
    kind: ControlKind, around: [ControlStyleLayer]
  ) throws {
    try expect(kind, in: [.automatic] + around, hasPaddings: [])
  }

  /// SwiftUI: 51 wide with a style of 10.
  @Test(arguments: ControlKind.allCases)
  func aStyleInsideAutomaticIsDrawnOverTheBuiltInLook(kind: ControlKind) throws {
    try expect(kind, in: [.around(10), .automatic, .around(100)], hasPaddings: [10])
  }

  /// SwiftUI: 51 wide in a style of 100.
  @Test(arguments: ControlKind.allCases)
  func automaticInTheBodyOfAStyleLeavesOutTheStylesAround(kind: ControlKind) throws {
    try expect(kind, in: [.automaticInBody(10), .around(100)], hasPaddings: [10])
  }

  /// SwiftUI: 31 wide in a style of 100; the padding is the calling style's own.
  @Test(arguments: ControlKind.allCases)
  func theBodyOfTheAutomaticStyleCalledByHandIsTheBuiltInLook(kind: ControlKind) throws {
    try expect(
      kind, in: [.automaticByHand(Self.near), .around(Self.far)], hasPaddings: [Self.near])
  }

  @Test(arguments: [(ControlKind.dial, ControlKind.button), (.button, .dial)])
  func aStyleOfAnotherControlChangesNothing(kind: ControlKind, other: ControlKind) throws {
    let control = kind.control(label: controlTitle)

    let styled = try screenBytes {
      other.set([.around(Self.near), .labelOnly(Self.far)], on: control)
    }

    #expect(try styled == screenBytes { kind.builtIn(label: controlTitle) })
  }

  @Test func theAutomaticButtonStyleIsTheBuiltInLookInsideAnotherStyle() throws {
    let button = RemoteButton("Go", action: ControlKind.action)

    let styled = try screenBytes {
      button.buttonStyle(.automatic).buttonStyle(.bordered)
    }

    #expect(try styled == screenBytes { button })
  }

  /// `.bordered` draws the label itself, so the prominent style around it adds nothing.
  @Test func aClientsButtonStyleFramesABuiltInOne() throws {
    struct FramedStyle: RemoteButtonStyle {
      let limit = DrawingLimit()

      @RemoteViewBuilder func makeBody(configuration: Configuration) -> some RemoteView {
        if limit.allowsAnotherDrawing() { RemoteStyledView(configuration).padding(4) }
      }
    }
    struct FramedBorderedStyle: RemoteButtonStyle {
      func makeBody(configuration: Configuration) -> some RemoteView {
        RemoteBorderedButtonStyle().makeBody(configuration: configuration).padding(4)
      }
    }
    let button = RemoteButton("Go", action: ControlKind.action)

    let chained = try screenBytes {
      button.buttonStyle(FramedStyle()).buttonStyle(.bordered).buttonStyle(.borderedProminent)
    }

    #expect(try chained == screenBytes { button.buttonStyle(FramedBorderedStyle()) })
  }

  @Test(arguments: ControlKind.allCases)
  func aControlInAForEachIsStyledEachTime(kind: ControlKind) throws {
    let control = kind.control(label: controlTitle)
    let layers: [ControlStyleLayer] = [.around(Self.near), .around(Self.far)]

    let styled = try screenBytes {
      kind.set(layers, on: RemoteVStack { RemoteForEach(0..<3) { _ in control } })
    }

    let written = kind.builtIn(label: controlTitle, paddings: [Self.far, Self.near])
    #expect(try styled == screenBytes { RemoteVStack { RemoteForEach(0..<3) { _ in written } } })
  }

  @Test(arguments: ControlKind.allCases)
  func encodingAgainWritesTheSameDocument(kind: ControlKind) throws {
    let screen = RemoteDocument.stateTestScreen {
      kind.set([.around(Self.near), .around(Self.far)], on: kind.control(label: controlTitle))
    }

    #expect(try screen.encode() == screen.encode())
  }

  /// A refused document leaves no style behind for the next one.
  @Test func aDocumentAfterOneRefusedInsideAStyleIsTheSame() throws {
    struct WidthThatIsNotANumberStyle: RemoteStyle {
      let limit = DrawingLimit()

      @RemoteViewBuilder func makeBody(configuration: DialConfiguration) -> some RemoteView {
        if limit.allowsAnotherDrawing() {
          RemoteStyledView(configuration).frame(width: RemoteFloat(Double.nan))
        }
      }
    }
    let dial = Dial { controlTitle }
    func chained() throws -> [UInt8] {
      try screenBytes { ControlKind.dial.set([.around(Self.near), .around(Self.far)], on: dial) }
    }
    let before = try chained()

    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try screenBytes {
        ControlKind.dial.set(
          [.around(Self.far)], on: dial.controlStyle(WidthThatIsNotANumberStyle()))
      }
    }

    #expect(try chained() == before)
  }
}
