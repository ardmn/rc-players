import RcCreation

/// A stateless view from a module built with `-disable-reflection-metadata`: no field records.
public struct TitleWithoutFieldMetadata: RemoteView {
  let title: RemoteString

  public init(title: RemoteString) { self.title = title }

  public var body: some RemoteView { RemoteText(title) }
}

/// A counter from the same module, whose state the writer cannot find.
public struct CounterWithoutFieldMetadata: RemoteView {
  public static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var count = 0

  public init() {}

  public var body: some RemoteView { RemoteText("Count \(count)") }
}
