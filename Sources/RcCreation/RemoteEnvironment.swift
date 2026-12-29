/// A value views read from their surroundings, as SwiftUI's `EnvironmentKey`. Views below a
/// ``RemoteView/environment(_:_:)`` modifier see the value it sets. A value that should change with
/// the theme goes into ``RemoteBaseTheme`` under its key instead.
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
  // Inlined with what reads it: a call for any key type costs as much as the lookup.
  @usableFromInline var values = RemoteKeyedValues()
  /// The nearest theme's base values, or `nil` outside any theme.
  var nearestBaseTheme: RemoteBaseTheme?

  public init() {}

  @inlinable
  public subscript<Key: RemoteEnvironmentKey>(key: Key.Type) -> Key.Value {
    get { self[set: key] ?? Key.defaultValue }
    set { values.set(newValue, for: key) }
  }

  /// The value set for `key`, or `nil` where none is. Setting `nil` removes it.
  @inlinable
  subscript<Key: RemoteEnvironmentKey>(set key: Key.Type) -> Key.Value? {
    get { values[key] }
    set { values[key] = newValue }
  }
}

/// Values of any type, each under the type of its key.
@usableFromInline
struct RemoteKeyedValues: Sendable {
  @usableFromInline var values: [ObjectIdentifier: any Sendable] = [:]

  @inlinable init() {}

  /// The value set for `key`, or `nil` where none is. Setting `nil` removes it.
  @inlinable
  subscript<Key: RemoteEnvironmentKey>(key: Key.Type) -> Key.Value? {
    get {
      // Without a value there is nothing to cast: a cast of `nil` is slow, and gives an optional
      // `Key.Value` instead of its default.
      guard let storedValue = values[ObjectIdentifier(key)] else { return nil }
      return storedValue as? Key.Value
    }
    set { values[ObjectIdentifier(key)] = newValue }
  }

  /// Sets a value that is there: as an optional it would be stored through a slow cast.
  @inlinable
  mutating func set<Key: RemoteEnvironmentKey>(_ value: Key.Value, for key: Key.Type) {
    values[ObjectIdentifier(key)] = value
  }
}

private struct TintKey: RemoteEnvironmentKey {
  static let defaultValue = RemoteBaseTheme.iOS18.accent
}

private struct ForegroundStyleKey: RemoteEnvironmentKey {
  static let defaultValue = RemoteBaseTheme.iOS18.label
}

extension RemoteEnvironmentValues {
  /// The colour text and icons take unless they set their own, as SwiftUI's `foregroundStyle`.
  ///
  /// A hierarchical style set here is the foreground it replaces, dimmed: `.secondary` within
  /// red is red at 60%, and within `.secondary`, the foreground at 36%. However it is set (the
  /// `foregroundStyle` modifier, `environment(\.foregroundStyle, _)`, an environment reader), the
  /// value read back is always a concrete colour.
  public var foregroundStyle: RemoteColor {
    get {
      self[set: ForegroundStyleKey.self] ?? nearestBaseTheme?.label
        ?? ForegroundStyleKey.defaultValue
    }
    set { self[ForegroundStyleKey.self] = newValue.resolved(against: foregroundStyle) }
  }

  /// The accent colour controls take, as SwiftUI's `tint`: the one set around them, or the theme's.
  public var tint: RemoteColor {
    get { self[set: TintKey.self] ?? nearestBaseTheme?.accent ?? TintKey.defaultValue }
    set { self[TintKey.self] = newValue }
  }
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

  @usableFromInline
  init(content: Content, transform: @escaping @Sendable (inout RemoteEnvironmentValues) -> Void) {
    self.content = content
    self.transform = transform
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.withEnvironment(transform) { () throws(RemoteEncodingError) in
      try writer.write(content)
    }
  }
}

// Asked directly: as a wrapper it is found only after a cast that fails.
extension RemoteEnvironmentContent: RemoteFlexWeightReporting {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    RcCreation.flexibleMembers(content, alongWidth: alongWidth)
  }
}

extension RemoteView {
  /// Sets an environment value for this view and everything inside it.
  @inlinable
  public func environment<Value: Sendable>(
    _ keyPath: WritableKeyPath<RemoteEnvironmentValues, Value> & Sendable, _ value: Value
  ) -> RemoteEnvironmentContent<Self> {
    // Inlined, a key path written at the call becomes a direct access; one passed as a value costs
    // several times more.
    RemoteEnvironmentContent(content: self) { $0[keyPath: keyPath] = value }
  }

  /// The colour of the text and icons inside this view that do not set their own.
  public func foregroundStyle(_ color: RemoteColor) -> RemoteEnvironmentContent<Self> {
    environment(\.foregroundStyle, color)
  }

  /// The accent colour for controls inside this view; `nil` returns to the theme's.
  public func tint(_ color: RemoteColor?) -> RemoteEnvironmentContent<Self> {
    RemoteEnvironmentContent(content: self) { $0[set: TintKey.self] = color }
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
