import RcCreation

/// What a chain of styles is expected to draw: the rules of the specification, over plain values.
struct ExpectedDrawing {
  var isBuiltIn = true
  /// From the innermost outwards.
  var paddings: [Double] = []
  /// The styles in force for a control in the label.
  var layersInLabel: [ControlStyleLayer] = []

  /// - Parameters:
  ///   - layers: The styles set around the control, the nearest first.
  ///   - themeStyle: The theme's style, which draws where no style is left.
  static func of(
    _ layers: [ControlStyleLayer], themeStyle: ControlStyleLayer? = nil
  ) -> ExpectedDrawing {
    guard let nearest = layers.first else {
      return themeStyle.map { of([$0]) } ?? ExpectedDrawing()
    }

    let around = Array(layers.dropFirst())
    return switch nearest {
    case .around(let padding): of(around, themeStyle: themeStyle).padded(padding)
    case .labelOnly(let padding):
      ExpectedDrawing(isBuiltIn: false, paddings: [padding], layersInLabel: around)
    case .automatic: of([], themeStyle: themeStyle)
    case .automaticInBody(let padding), .automaticByHand(let padding):
      of([], themeStyle: themeStyle).padded(padding)
    }
  }

  private func padded(_ padding: Double) -> ExpectedDrawing {
    ExpectedDrawing(
      isBuiltIn: isBuiltIn, paddings: paddings + [padding], layersInLabel: layersInLabel)
  }
}

/// Controls of one kind, each in the label of the one before.
struct NestedControls: CustomStringConvertible, Sendable {
  /// The styles set on each control, the outermost control first and its nearest style first.
  let levels: [[ControlStyleLayer]]

  var description: String { "\(levels)" }

  func styled(_ kind: ControlKind, limit: DrawingLimit = DrawingLimit()) -> AnyRemoteView {
    levels.reversed().reduce(AnyRemoteView(controlTitle)) { label, layers in
      kind.set(layers, on: kind.control(label: label), limit: limit)
    }
  }

  /// The same controls written without a style.
  func written(_ kind: ControlKind, themeStyle: ControlStyleLayer? = nil) -> AnyRemoteView {
    Self.written(kind, levels: levels[...], inside: [], themeStyle: themeStyle)
  }

  private static func written(
    _ kind: ControlKind, levels: ArraySlice<[ControlStyleLayer]>, inside: [ControlStyleLayer],
    themeStyle: ControlStyleLayer?
  ) -> AnyRemoteView {
    guard let layers = levels.first else { return AnyRemoteView(controlTitle) }

    let drawing = ExpectedDrawing.of(layers + inside, themeStyle: themeStyle)
    let label = written(
      kind, levels: levels.dropFirst(), inside: drawing.layersInLabel, themeStyle: themeStyle)
    return drawing.isBuiltIn
      ? kind.builtIn(label: label, paddings: drawing.paddings)
      : kind.labelOnly(label: label, paddings: drawing.paddings)
  }
}

extension NestedControls {
  /// A style of each sort, with a padding that tells its place in the chain.
  private static func everyLayer(padding: Double) -> [ControlStyleLayer] {
    [
      .around(padding), .labelOnly(padding), .automatic, .automaticInBody(padding),
      .automaticByHand(padding),
    ]
  }

  /// No style, each one, and each pair in both orders.
  static let everyChainOfTwo: [[ControlStyleLayer]] = {
    let nearest = everyLayer(padding: 1)
    let pairs = nearest.flatMap { near in everyLayer(padding: 2).map { [near, $0] } }
    return [[]] + nearest.map { [$0] } + pairs
  }()

  /// One control in every chain of up to two styles.
  static let alone = everyChainOfTwo.map { NestedControls(levels: [$0]) }

  /// A control in a label: each style or none on it, in every chain on the outer one.
  static let inALabel: [NestedControls] = {
    let onTheInnerControl = [[]] + everyLayer(padding: 4).map { [$0] }
    return everyChainOfTwo.flatMap { outer in
      onTheInnerControl.map { NestedControls(levels: [outer, $0]) }
    }
  }()

  /// Up to three controls in up to four styles each, the same on every run.
  static let random: [NestedControls] = {
    let numberOfScenes = 60
    var generator = SeededGenerator(state: 1)
    return (0..<numberOfScenes).map { _ in
      let levels = (0..<Int.random(in: 1...3, using: &generator)).map { _ in
        (0..<Int.random(in: 0...4, using: &generator)).compactMap { index in
          everyLayer(padding: Double(index + 1)).randomElement(using: &generator)
        }
      }
      return NestedControls(levels: levels)
    }
  }()
}

/// Where a styled control stands.
enum ControlPlace: CaseIterable, Sendable {
  case alone, row, column, switchBranch, disabled

  @RemoteViewBuilder func screen(of control: AnyRemoteView) -> some RemoteView {
    switch self {
    case .alone: control
    // Without a spacing, so the gap is the automatic one.
    case .row:
      RemoteHStack {
        control
        RemoteText("Beside")
      }
    case .column:
      RemoteVStack {
        control
        RemoteText("Below")
      }
    case .switchBranch:
      RemoteSwitch(RemoteVariable("isShown", default: true)) { isShown in
        if isShown { control } else { RemoteText("Hidden") }
      }
    case .disabled: control.disabled()
    }
  }
}
