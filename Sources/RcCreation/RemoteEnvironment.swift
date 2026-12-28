/// A value views read from their surroundings, as SwiftUI's `EnvironmentKey`. Component libraries
/// define keys for their themes; views below a ``RemoteView/environment(_:_:)`` modifier see the
/// value it sets.
///
/// ```swift
/// struct AccentKey: RemoteEnvironmentKey {
///   static let defaultValue = RemoteColor.blue
/// }
/// extension RemoteEnvironmentValues {
///   var accent: RemoteColor {
///     get { self[AccentKey.self] }
///     set { self[AccentKey.self] = newValue }
///   }
/// }
/// ```
public protocol RemoteEnvironmentKey {
  associatedtype Value: Sendable
  static var defaultValue: Value { get }
}

/// The values a view's surroundings set, by key.
public struct RemoteEnvironmentValues: Sendable {
  private var values: [ObjectIdentifier: any Sendable] = [:]

  public init() {}

  public subscript<Key: RemoteEnvironmentKey>(key: Key.Type) -> Key.Value {
    get { values[ObjectIdentifier(key)] as? Key.Value ?? Key.defaultValue }
    set { values[ObjectIdentifier(key)] = newValue }
  }
}

/// The accent colour of controls, and whether the author chose it with `tint`.
package struct RemoteAccent: Sendable {
  package let color: RemoteColor
  package let isTint: Bool

  /// The accent of a surrounding where no `tint` is set.
  package static func standard(_ color: RemoteColor) -> RemoteAccent {
    RemoteAccent(color: color, isTint: false)
  }
}

private struct AccentKey: RemoteEnvironmentKey {
  /// SwiftUI's default accent.
  static let defaultValue = RemoteAccent.standard(.blue)
}

/// The colour around a view, and whether it is a weaker level where no colour is set: a share of
/// black or white here, a grey of its own in SwiftUI.
private struct RemoteForeground: Sendable {
  let color: RemoteColor
  let isLabelLevel: Bool

  func replaced(by style: RemoteColor, isFirst: Bool) -> RemoteForeground {
    RemoteForeground(
      color: style.resolved(against: color),
      isLabelLevel: isLabelLevel ? style.isLevel : isFirst && style.isWeakerLevel)
  }
}

private struct ForegroundStyleKey: RemoteEnvironmentKey {
  static let defaultValue = RemoteForeground(color: .label, isLabelLevel: false)
}

extension RemoteEnvironmentValues {
  /// The colour text and icons take unless they set their own, as SwiftUI's `foregroundStyle`.
  ///
  /// A hierarchical style set here is the foreground it replaces, dimmed: `.secondary` within
  /// red is red at 60%, and within `.secondary`, the foreground at 36%. However it is set (the
  /// `foregroundStyle` modifier, `environment(\.foregroundStyle, _)`, an environment reader), the
  /// value read back is always a concrete colour.
  public var foregroundStyle: RemoteColor {
    get { self[ForegroundStyleKey.self].color }
    set {
      self[ForegroundStyleKey.self] = self[ForegroundStyleKey.self].replaced(
        by: newValue, isFirst: !hasForegroundStyle)
    }
  }

  /// The accent colour controls take, as SwiftUI's `tint`: blue unless one is set.
  public var tint: RemoteColor {
    get { accent.color }
    set { accent = RemoteAccent(color: newValue, isTint: true) }
  }

  package var accent: RemoteAccent {
    get { self[AccentKey.self] }
    set { self[AccentKey.self] = newValue }
  }

  package var hasForegroundStyle: Bool {
    values[ObjectIdentifier(ForegroundStyleKey.self)] != nil
  }

  /// Whether the foreground is a weaker level such as `.secondary` where no colour is set.
  package var isForegroundALabelLevel: Bool { self[ForegroundStyleKey.self].isLabelLevel }
}

/// A view and an environment change for it and everything inside it.
///
/// What `environment(_:_:)` and the modifiers built on it (`font`, `foregroundStyle`, …) return:
/// a concrete type rather than `some RemoteView`, so its type can be inferred inside a `for` loop.
public struct RemoteEnvironmentContent<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteContentWrapping
{
  public typealias Body = Never

  package var wrappedContent: any RemoteStackContent { content }

  let content: Content
  let transform: @Sendable (inout RemoteEnvironmentValues) -> Void

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.withEnvironment(transform) { () throws(RemoteEncodingError) in
      try writer.write(content)
    }
  }
}

extension RemoteView {
  /// Sets an environment value for this view and everything inside it.
  public func environment<Value: Sendable>(
    _ keyPath: WritableKeyPath<RemoteEnvironmentValues, Value> & Sendable, _ value: Value
  ) -> RemoteEnvironmentContent<Self> {
    RemoteEnvironmentContent(content: self) { $0[keyPath: keyPath] = value }
  }

  /// The colour of the text and icons inside this view that do not set their own.
  public func foregroundStyle(_ color: RemoteColor) -> RemoteEnvironmentContent<Self> {
    environment(\.foregroundStyle, color)
  }

  /// The accent colour for controls inside this view.
  public func tint(_ color: RemoteColor) -> RemoteEnvironmentContent<Self> {
    environment(\.tint, color)
  }
}

/// Builds its content from the environment it is written in, as a SwiftUI view reads
/// `@Environment`:
///
/// ```swift
/// RemoteEnvironmentReader { environment in
///   RemoteColor.fixed(.white).background(environment.tint)
/// }
/// ```
public struct RemoteEnvironmentReader<Content: RemoteView>: RemoteView, RemotePrimitive {
  public typealias Body = Never

  let content: @Sendable (RemoteEnvironmentValues) -> Content

  public init(@RemoteViewBuilder content: @escaping @Sendable (RemoteEnvironmentValues) -> Content)
  {
    self.content = content
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(content(writer.environment))
  }
}
