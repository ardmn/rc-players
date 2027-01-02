import Foundation
import RcCreation
import RcCreationAppleUI

/// A client's own control, whose label is any view.
struct DialConfiguration: RemoteStyleConfiguration {
  let label: AnyRemoteView

  static var builtInStyle: RingDialStyle { RingDialStyle() }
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
  /// Above the 15 of the largest scene, three controls in four styles and their built-in one, and few
  /// enough for a chain that does not end to fail its comparison before the stack is full.
  private static let mostDrawings = 20

  private let lock = NSLock()
  private var drawings = 0

  func allowsAnotherDrawing() -> Bool {
    lock.withLock {
      drawings += 1
      return drawings <= Self.mostDrawings
    }
  }
}

/// The paddings of the styles that were measured in SwiftUI.
enum MeasuredPadding {
  static let near = 10.0
  static let far = 100.0
}

/// One style set on a control, with the padding it adds.
enum ControlStyleLayer: Hashable, Sendable {
  case automatic
  case style(Sort, padding: Double)

  enum Sort: Hashable, Sendable {
    /// Draws the control as the style around does.
    case around
    /// Draws the label alone.
    case labelOnly
    /// Draws the control and says `.automatic` in its own body.
    case automaticInBody
    /// Calls the automatic style's `makeBody` itself.
    case automaticByHand
  }

  static func around(_ padding: Double) -> Self { .style(.around, padding: padding) }
  static func labelOnly(_ padding: Double) -> Self { .style(.labelOnly, padding: padding) }
  static func automaticInBody(_ padding: Double) -> Self {
    .style(.automaticInBody, padding: padding)
  }
  static func automaticByHand(_ padding: Double) -> Self {
    .style(.automaticByHand, padding: padding)
  }
}

/// A client's style for any control, of one sort.
struct LayerStyle<Control: LabelledConfiguration>: RemoteStyle {
  let sort: ControlStyleLayer.Sort
  let padding: Double
  let limit: DrawingLimit

  @RemoteViewBuilder func makeBody(configuration: Control) -> some RemoteView {
    if limit.allowsAnotherDrawing() {
      switch sort {
      case .around: RemoteStyledView(configuration).padding(RemoteFloat(padding))
      case .labelOnly: configuration.anyLabel.padding(RemoteFloat(padding))
      case .automaticInBody:
        RemoteStyledView(configuration).padding(RemoteFloat(padding))
          .controlStyle(RemoteAutomaticStyle<Control>())
      case .automaticByHand:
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
      switch layer {
      case .automatic: AnyRemoteView(view.controlStyle(RemoteAutomaticStyle<Control>()))
      case .style(let sort, let padding):
        AnyRemoteView(
          view.controlStyle(LayerStyle<Control>(sort: sort, padding: padding, limit: limit)))
      }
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
