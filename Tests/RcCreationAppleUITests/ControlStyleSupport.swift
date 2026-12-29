import Foundation
import RcCreation
import RcCreationAppleUI

/// A client's own control, whose label is any view.
struct DialConfiguration: RemoteStyleConfiguration {
  let label: AnyRemoteView

  static var builtInStyle: RingDialStyle { RingDialStyle() }

  func mapLabels(_ transform: (AnyRemoteView) -> AnyRemoteView) -> Self {
    Self(label: transform(label))
  }
}

/// The built-in look of a dial. Its background tells it from a style that draws the label alone.
struct RingDialStyle: RemoteStyle {
  func makeBody(configuration: DialConfiguration) -> some RemoteView {
    configuration.label.background(.red)
  }
}

struct Dial<Label: RemoteView>: RemoteView {
  @RemoteViewBuilder let label: Label

  var body: some RemoteView {
    RemoteStyledView(DialConfiguration(label: AnyRemoteView(label)))
  }
}

/// Counts how often the styles of one document are drawn. Past the limit they draw a text, so a
/// chain that would never end fails its comparison.
final class DrawingLimit: @unchecked Sendable {
  /// Above the 15 of the largest scene, three controls in four styles and a theme's each, and few
  /// enough for a chain that does not end to fail its comparison before the stack is full.
  private static let mostDrawings = 20

  private let lock = NSLock()
  private var drawings = 0

  var isExceeded: Bool { lock.withLock { drawings > Self.mostDrawings } }

  func allowsAnotherDrawing() -> Bool {
    lock.withLock {
      drawings += 1
      return drawings <= Self.mostDrawings
    }
  }
}

/// One style set on a control, with the padding it adds.
enum ControlStyleLayer: Hashable, Sendable {
  /// Draws the control as the style around does.
  case around(Double)
  /// Draws the label alone.
  case labelOnly(Double)
  case automatic
  /// Draws the control and says `.automatic` in its own body.
  case automaticInBody(Double)
  /// Calls the automatic style's `makeBody` itself.
  case automaticByHand(Double)
}

/// A client's style for any control, drawn as `layer` says.
struct LayerStyle<Control: LabelledConfiguration>: RemoteStyle {
  let layer: ControlStyleLayer
  let limit: DrawingLimit

  @RemoteViewBuilder func makeBody(configuration: Control) -> some RemoteView {
    if limit.allowsAnotherDrawing() {
      switch layer {
      case .around(let padding): RemoteStyledView(configuration).padding(RemoteFloat(padding))
      case .labelOnly(let padding): configuration.anyLabel.padding(RemoteFloat(padding))
      case .automatic: RemoteStyledView(configuration).controlStyle(RemoteAutomaticStyle<Control>())
      case .automaticInBody(let padding):
        RemoteStyledView(configuration).padding(RemoteFloat(padding))
          .controlStyle(RemoteAutomaticStyle<Control>())
      case .automaticByHand(let padding):
        RemoteAutomaticStyle<Control>().makeBody(configuration: configuration)
          .padding(RemoteFloat(padding))
      }
    } else {
      RemoteText("Drawn too often")
    }
  }
}

/// A configuration whose label the test's styles can draw.
protocol LabelledConfiguration: RemoteStyleConfiguration {
  var anyLabel: AnyRemoteView { get }
}

extension DialConfiguration: LabelledConfiguration {
  var anyLabel: AnyRemoteView { label }
}

extension RemoteButtonStyleConfiguration: LabelledConfiguration {
  var anyLabel: AnyRemoteView { AnyRemoteView(label) }
}

extension RemoteView {
  /// This view inside `layers`, the nearest first.
  func styled<Control: LabelledConfiguration>(
    _ layers: [ControlStyleLayer], for control: Control.Type, limit: DrawingLimit
  ) -> AnyRemoteView {
    layers.reduce(AnyRemoteView(self)) { view, layer in
      layer == .automatic
        ? AnyRemoteView(view.controlStyle(RemoteAutomaticStyle<Control>()))
        : AnyRemoteView(view.controlStyle(LayerStyle<Control>(layer: layer, limit: limit)))
    }
  }

  /// This view with `paddings`, the innermost first.
  func padded(_ paddings: [Double]) -> AnyRemoteView {
    paddings.reduce(AnyRemoteView(self)) { view, padding in
      AnyRemoteView(view.padding(RemoteFloat(padding)))
    }
  }
}

/// The control a style is set on: the library's or a client's.
enum ControlKind: CaseIterable, Sendable {
  case dial, button

  static let action = RemoteAction.host("go")

  func control(label: some RemoteView) -> AnyRemoteView {
    switch self {
    case .dial: AnyRemoteView(Dial { label })
    case .button: AnyRemoteView(RemoteButton(action: Self.action) { label })
    }
  }

  func set(
    _ layers: [ControlStyleLayer], on view: some RemoteView, limit: DrawingLimit = DrawingLimit()
  ) -> AnyRemoteView {
    switch self {
    case .dial: view.styled(layers, for: DialConfiguration.self, limit: limit)
    case .button: view.styled(layers, for: RemoteButtonStyleConfiguration.self, limit: limit)
    }
  }

  /// The control in its built-in look with `paddings`, the innermost first, written without a style.
  /// A button's built-in look is its label, and its tap area holds what a style adds.
  func builtIn(label: some RemoteView, paddings: [Double] = []) -> AnyRemoteView {
    switch self {
    case .dial: label.background(.red).padded(paddings)
    case .button: labelOnly(label: label, paddings: paddings)
    }
  }

  /// The control as a style that draws the label alone leaves it, written without a style.
  func labelOnly(label: some RemoteView, paddings: [Double]) -> AnyRemoteView {
    switch self {
    case .dial: label.padded(paddings)
    case .button: AnyRemoteView(RemoteButton(action: Self.action) { label.padded(paddings) })
    }
  }
}

/// The bytes of a small screen of `content`.
func screenBytes(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> [UInt8] {
  try RemoteDocument.stateTestScreen(content: content).encode()
}

/// The text every tested control has as its label.
let controlTitle = RemoteText("x")
