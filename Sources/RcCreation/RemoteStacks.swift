import RcWireOperations

/// Where a view sits across a vertical stack, or along the horizontal axis of a z-stack.
public enum RemoteHorizontalAlignment: Hashable, Sendable {
  case leading, center, trailing

  var wire: Int32 {
    switch self {
    case .leading: BoxLayout.start
    case .center: BoxLayout.center
    case .trailing: BoxLayout.end
    }
  }
}

/// Where a view sits across a horizontal stack, or along the vertical axis of a z-stack.
public enum RemoteVerticalAlignment: Hashable, Sendable {
  case top, center, bottom

  var wire: Int32 {
    switch self {
    case .top: BoxLayout.top
    case .center: BoxLayout.center
    case .bottom: BoxLayout.bottom
    }
  }
}

/// A position on both axes, for ``RemoteZStack``.
public struct RemoteAlignment: Hashable, Sendable {
  public var horizontal: RemoteHorizontalAlignment
  public var vertical: RemoteVerticalAlignment

  public init(horizontal: RemoteHorizontalAlignment, vertical: RemoteVerticalAlignment) {
    self.horizontal = horizontal
    self.vertical = vertical
  }

  public static let topLeading = RemoteAlignment(horizontal: .leading, vertical: .top)
  public static let top = RemoteAlignment(horizontal: .center, vertical: .top)
  public static let topTrailing = RemoteAlignment(horizontal: .trailing, vertical: .top)
  public static let leading = RemoteAlignment(horizontal: .leading, vertical: .center)
  public static let center = RemoteAlignment(horizontal: .center, vertical: .center)
  public static let trailing = RemoteAlignment(horizontal: .trailing, vertical: .center)
  public static let bottomLeading = RemoteAlignment(horizontal: .leading, vertical: .bottom)
  public static let bottom = RemoteAlignment(horizontal: .center, vertical: .bottom)
  public static let bottomTrailing = RemoteAlignment(horizontal: .trailing, vertical: .bottom)
}

/// How a horizontal stack places its children along its width when they leave space over.
public enum RemoteHorizontalDistribution: Hashable, Sendable {
  /// Packed at the leading edge (the default).
  case leading
  case center
  case trailing
  /// The first and last at the edges, the rest evenly between.
  case spaceBetween
  /// Equal space around each child, so half as much at the edges.
  case spaceAround
  /// Equal space between the children and at the edges.
  case spaceEvenly

  var wire: Int32 {
    switch self {
    case .leading: RowLayout.start
    case .center: RowLayout.center
    case .trailing: RowLayout.end
    case .spaceBetween: RowLayout.spaceBetween
    case .spaceAround: RowLayout.spaceAround
    case .spaceEvenly: RowLayout.spaceEvenly
    }
  }
}

/// How a vertical stack places its children along its height when they leave space over.
public enum RemoteVerticalDistribution: Hashable, Sendable {
  /// Packed at the top (the default).
  case top
  case center
  case bottom
  case spaceBetween
  case spaceAround
  case spaceEvenly

  var wire: Int32 {
    switch self {
    case .top: ColumnLayout.top
    case .center: ColumnLayout.center
    case .bottom: ColumnLayout.bottom
    case .spaceBetween: ColumnLayout.spaceBetween
    case .spaceAround: ColumnLayout.spaceAround
    case .spaceEvenly: ColumnLayout.spaceEvenly
    }
  }
}

/// Children side by side, as SwiftUI's `HStack` (a Compose `Row`).
///
/// ```swift
/// RemoteHStack(alignment: .center, spacing: 12) {
///   Avatar().frame(width: 40, height: 40)
///   RemoteText("Title").flexWeight(1)
/// }
/// ```
public struct RemoteHStack<Content: RemoteStackContent>: RemoteView, RemotePrimitive,
  RemoteSpacingReporting
{
  public typealias Body = Never

  let alignment: RemoteVerticalAlignment
  let spacing: Double?
  let distribution: RemoteHorizontalDistribution
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's height.
  ///   - spacing: Points between adjacent children, or `nil` for SwiftUI's automatic spacing:
  ///     8 points, and none beside a spacer.
  ///   - distribution: Where the children sit when they leave width over.
  public init(
    alignment: RemoteVerticalAlignment = .center, spacing: Double? = nil,
    distribution: RemoteHorizontalDistribution = .leading,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing
    self.distribution = distribution
    self.content = content()
  }

  func memberLayout(along axis: RemoteStackAxis, in environment: RemoteEnvironmentValues)
    -> RemoteMemberLayout
  {
    stackLayout(
      members: stackMembers(content, in: environment), stackAxis: .horizontal, along: axis,
      in: environment)
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    let environment = writer.environment
    let members = stackMembers(content, in: environment)
    let layouts = members.map { member in
      RcCreation.memberLayout(of: member, along: .horizontal, in: environment)
    }
    let gaps = RemoteStackGapLayout(
      gaps: try stackGaps(layouts: layouts, explicit: spacing, axis: .horizontal),
      hasFlexibleMember: layouts.contains(where: \.isFlexible))
    let layout = RowLayout(
      componentId: componentID, animationId: IdEncoding.noId,
      horizontalPositioning: distribution.wire, verticalPositioning: alignment.wire,
      spacedBy: try writer.pixels(gaps.spacedBy))
    try writer.writeLayout(
      .rowLayout(layout), kind: .horizontalStack,
      content: gaps.children(members: members, axis: .horizontal))
  }
}

/// Children one above another, as SwiftUI's `VStack` (a Compose `Column`).
public struct RemoteVStack<Content: RemoteStackContent>: RemoteView, RemotePrimitive,
  RemoteSpacingReporting
{
  public typealias Body = Never

  let alignment: RemoteHorizontalAlignment
  let spacing: Double?
  let distribution: RemoteVerticalDistribution
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's width.
  ///   - spacing: Points between adjacent children, or `nil` for SwiftUI's automatic spacing:
  ///     8 points, none beside a spacer, and none between two text lines. SwiftUI varies the
  ///     gaps beside text by font, by up to a few points.
  ///   - distribution: Where the children sit when they leave height over.
  public init(
    alignment: RemoteHorizontalAlignment = .center, spacing: Double? = nil,
    distribution: RemoteVerticalDistribution = .top,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing
    self.distribution = distribution
    self.content = content()
  }

  func memberLayout(along axis: RemoteStackAxis, in environment: RemoteEnvironmentValues)
    -> RemoteMemberLayout
  {
    stackLayout(
      members: stackMembers(content, in: environment), stackAxis: .vertical, along: axis,
      in: environment)
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    let environment = writer.environment
    let members = stackMembers(content, in: environment)
    let layouts = members.map { member in
      RcCreation.memberLayout(of: member, along: .vertical, in: environment)
    }
    let gaps = RemoteStackGapLayout(
      gaps: try stackGaps(layouts: layouts, explicit: spacing, axis: .vertical),
      hasFlexibleMember: layouts.contains(where: \.isFlexible))
    let layout = ColumnLayout(
      componentId: componentID, animationId: IdEncoding.noId,
      horizontalPositioning: alignment.wire, verticalPositioning: distribution.wire,
      spacedBy: try writer.pixels(gaps.spacedBy))
    try writer.writeLayout(
      .columnLayout(layout), kind: .verticalStack,
      content: gaps.children(members: members, axis: .vertical))
  }
}

/// Children on top of each other, later ones in front, as SwiftUI's `ZStack` (a Compose `Box`).
public struct RemoteZStack<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteSpacingReporting
{
  public typealias Body = Never

  let alignment: RemoteAlignment
  let content: Content

  public init(
    alignment: RemoteAlignment = .center, @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.content = content()
  }

  /// Its members overlap, so all of them face every neighbour.
  func memberLayout(along axis: RemoteStackAxis, in environment: RemoteEnvironmentValues)
    -> RemoteMemberLayout
  {
    overlappingLayout(members: stackMembers(content, in: environment), along: axis, in: environment)
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    let layout = BoxLayout(
      componentId: componentID, animationId: IdEncoding.noId,
      horizontalPositioning: alignment.horizontal.wire,
      verticalPositioning: alignment.vertical.wire)
    try writer.writeLayout(.boxLayout(layout), kind: .zStack, content: content)
  }
}

/// Space, as SwiftUI's `Spacer`: in a stack it shares the leftover space, or with `length:` is a
/// fixed gap; the stack's automatic spacing leaves no gap beside it.
public struct RemoteSpacer: RemoteView, RemotePrimitive, RemoteSpacingReporting {
  public typealias Body = Never

  let length: RemoteFloat?
  let minLength: Double

  /// Flexible space, at least SwiftUI's default minimum (8 points) along the stack.
  public init() { self.init(minLength: nil) }

  /// Flexible space, at least `minLength` points along the stack, or SwiftUI's default minimum
  /// (8 points) when `nil`.
  public init(minLength: Double?) {
    length = nil
    self.minLength = minLength ?? RemoteLayoutMetrics.spacerMinLength
  }

  /// A gap of `length` points along the enclosing stack.
  public init(length: RemoteFloat) {
    self.length = length
    minLength = 0
  }

  /// A flexible spacer shares a stack's leftover space, as a flex-weighted child does.
  func memberLayout(along axis: RemoteStackAxis, in environment: RemoteEnvironmentValues)
    -> RemoteMemberLayout
  {
    RemoteMemberLayout(isFlexible: length == nil, spacing: .spacer)
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeSpacer(length: length, minLength: minLength)
  }
}
