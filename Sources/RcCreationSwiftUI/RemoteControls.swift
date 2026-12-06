import RcCreation
import RcCreationAppleUI
import RcCreationFoundation

public typealias RemoteAppleTheme = RcCreationAppleUI.RemoteAppleTheme

public struct RemoteLabel: RemoteView {
  private let label: RcCreationFoundation.RemoteLabel

  public init(_ title: RemoteString, symbol: RemoteSymbol) {
    label = RcCreationFoundation.RemoteLabel(title, symbol: symbol)
  }

  @_disfavoredOverload
  public init(_ title: some StringProtocol, symbol: RemoteSymbol) {
    self.init(RemoteString(String(title)), symbol: symbol)
  }

  public var body: some RemoteView { AuthoredView(body: label) }
}

public struct RemoteDivider: RemoteView {
  public typealias Axis = RcCreationFoundation.RemoteDivider.Axis

  private let axis: Axis?
  private let color: RcCreation.RemoteColor

  /// Separates items across the enclosing stack's minor axis. On its own it runs horizontally.
  public init() {
    axis = nil
    color = .separator
  }

  public init(_ axis: Axis) {
    self.axis = axis
    color = .separator
  }

  public init(_ axis: Axis = .horizontal, color: RemoteColor) {
    self.axis = axis
    self.color = color.value
  }

  public var body: some RemoteView { DividerLine(axis: axis, color: color) }
}

private struct DividerLine: RemoteView, RcCreation.RemotePrimitive {
  typealias Body = Never

  let axis: RemoteDivider.Axis?
  let color: RcCreation.RemoteColor

  package func write(to writer: RcCreation.RemoteWriter) throws(RemoteEncodingError) {
    let axis = axis ?? (writer.authoringStackAxis == .horizontal ? .vertical : .horizontal)
    try writer.write(RcCreationFoundation.RemoteDivider(axis, color: color))
  }
}

public struct RemoteList<Content: RemoteView>: RemoteView {
  private let list: RcCreationAppleUI.RemoteList<Content>

  public init(@RemoteViewBuilder content: () -> Content) {
    list = RcCreationAppleUI.RemoteList(content: content)
  }

  public var body: some RemoteView { AuthoredView(body: list) }
}

public typealias RemoteRowsBuilder = RcCreationAppleUI.RemoteRowsBuilder
public struct RemoteSection: RemoteView {
  private let section: RcCreationAppleUI.RemoteSection

  public init(
    _ header: RemoteString? = nil, footer: RemoteString? = nil,
    @RemoteRowsBuilder rows: () -> [AnyRemoteView]
  ) {
    section = RcCreationAppleUI.RemoteSection(header, footer: footer, rows: rows)
  }

  public var body: some RemoteView { AuthoredView(body: section) }
}

public struct RemoteToggle: RemoteView {
  private let toggle: RcCreationAppleUI.RemoteToggle

  public init(_ title: RemoteString, isOn: RemoteVariable<Bool>) {
    toggle = RcCreationAppleUI.RemoteToggle(title, isOn: isOn)
  }

  public var body: some RemoteView { AuthoredView(body: toggle) }
}

public struct RemoteStepper: RemoteView {
  private let stepper: RcCreationAppleUI.RemoteStepper

  public init(
    _ title: RemoteString, value: RemoteVariable<Double>, in range: ClosedRange<Double>,
    step: Double = 1
  ) {
    stepper = RcCreationAppleUI.RemoteStepper(title, value: value, in: range, step: step)
  }

  public var body: some RemoteView { AuthoredView(body: stepper) }
}

public typealias RemoteProgressViewStyle = RcCreationAppleUI.RemoteProgressViewStyle
public struct RemoteProgressView: RemoteView {
  private let progress: RcCreationAppleUI.RemoteProgressView

  public init(_ title: RemoteString? = nil, value: RemoteFloat, total: Double = 1) {
    progress = RcCreationAppleUI.RemoteProgressView(title, value: value, total: total)
  }

  public init(_ title: RemoteString? = nil) {
    progress = RcCreationAppleUI.RemoteProgressView(title)
  }

  private init(_ progress: RcCreationAppleUI.RemoteProgressView) { self.progress = progress }

  public func progressViewStyle(_ style: RemoteProgressViewStyle) -> RemoteProgressView {
    RemoteProgressView(progress.progressViewStyle(style))
  }

  public var body: some RemoteView { AuthoredView(body: progress) }
}

public typealias RemoteGaugeStyle = RcCreationAppleUI.RemoteGaugeStyle
public struct RemoteGauge: RemoteView {
  private let gauge: RcCreationAppleUI.RemoteGauge

  public init(
    value: RemoteFloat, in range: ClosedRange<Double> = 0...1, label: RemoteString? = nil,
    currentValueLabel: RemoteString? = nil, minimumValueLabel: RemoteString? = nil,
    maximumValueLabel: RemoteString? = nil
  ) {
    gauge = RcCreationAppleUI.RemoteGauge(
      value: value, in: range, label: label, currentValueLabel: currentValueLabel,
      minimumValueLabel: minimumValueLabel, maximumValueLabel: maximumValueLabel)
  }

  private init(_ gauge: RcCreationAppleUI.RemoteGauge) { self.gauge = gauge }

  public func gaugeStyle(_ style: RemoteGaugeStyle) -> RemoteGauge {
    RemoteGauge(gauge.gaugeStyle(style))
  }

  public var body: some RemoteView { AuthoredView(body: gauge) }
}
