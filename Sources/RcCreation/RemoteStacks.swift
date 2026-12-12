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

/// Where a stack places its children along its axis when they leave space over.
protocol RemoteStackDistribution: Equatable {
  static var spaceBetween: Self { get }
  static var spaceAround: Self { get }
  static var spaceEvenly: Self { get }
}

extension RemoteStackDistribution {
  /// Whether the layout shares the room left over between its children: AndroidX adds
  /// `spacedBy` on top of that share (`RowLayout.java:553-558`, `ColumnLayout.java:477-482`).
  var sharesLeftoverRoom: Bool {
    self == .spaceBetween || self == .spaceAround || self == .spaceEvenly
  }
}

/// How a horizontal stack places its children along its width when they leave space over.
public enum RemoteHorizontalDistribution: Hashable, Sendable, RemoteStackDistribution {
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
public enum RemoteVerticalDistribution: Hashable, Sendable, RemoteStackDistribution {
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
  RemoteStackMemberPlanning
{
  public typealias Body = Never

  let alignment: RemoteVerticalAlignment
  let spacing: Double?
  let distribution: RemoteHorizontalDistribution
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's height.
  ///   - spacing: Points between adjacent children, or `nil` for SwiftUI's automatic spacing:
  ///     8 points, and none beside a spacer. A child hidden at play time leaves no gap.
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

  func stackMembers(
    along axis: RemoteAxis, in environment: RemoteEnvironmentValues, overlapping _: Bool
  ) -> [RemoteStackMember] {
    let members = stackPlan(content, along: .horizontal, in: environment)
    return [
      RemoteStackMember(
        content: planned(members), members: members, overlap: axis != .horizontal)
    ]
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try planned(stackPlan(content, along: .horizontal, in: writer.environment)).write(to: writer)
  }

  private func planned(_ members: [RemoteStackMember]) -> RemotePlannedStack {
    RemotePlannedStack(
      axis: .horizontal, positioning: (distribution.wire, alignment.wire), spacing: spacing,
      sharesLeftoverRoom: distribution.sharesLeftoverRoom, members: members)
  }
}

/// Children one above another, as SwiftUI's `VStack` (a Compose `Column`).
public struct RemoteVStack<Content: RemoteStackContent>: RemoteView, RemotePrimitive,
  RemoteStackMemberPlanning
{
  public typealias Body = Never

  let alignment: RemoteHorizontalAlignment
  let spacing: Double?
  let distribution: RemoteVerticalDistribution
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's width.
  ///   - spacing: Points between adjacent children, or `nil` for SwiftUI's automatic spacing:
  ///     8 points, none beside a spacer, and beside a text line the gap iOS SwiftUI sets from
  ///     the text's size. A child hidden at play time leaves no gap.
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

  func stackMembers(
    along axis: RemoteAxis, in environment: RemoteEnvironmentValues, overlapping _: Bool
  ) -> [RemoteStackMember] {
    let members = stackPlan(content, along: .vertical, in: environment)
    return [
      RemoteStackMember(content: planned(members), members: members, overlap: axis != .vertical)
    ]
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try planned(stackPlan(content, along: .vertical, in: writer.environment)).write(to: writer)
  }

  private func planned(_ members: [RemoteStackMember]) -> RemotePlannedStack {
    RemotePlannedStack(
      axis: .vertical, positioning: (alignment.wire, distribution.wire), spacing: spacing,
      sharesLeftoverRoom: distribution.sharesLeftoverRoom, members: members)
  }
}

/// Children on top of each other, later ones in front, as SwiftUI's `ZStack` (a Compose `Box`).
public struct RemoteZStack<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteStackMemberPlanning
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
  func stackMembers(
    along axis: RemoteAxis, in environment: RemoteEnvironmentValues, overlapping _: Bool
  ) -> [RemoteStackMember] {
    let members = stackPlan(content, along: axis, in: environment, overlapping: true)
    return [RemoteStackMember(content: planned(members), members: members, overlap: true)]
  }

  /// The axis only decides how nested stacks space as members along it, which an overlapping
  /// layout does not use.
  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try planned(stackPlan(content, along: .vertical, in: writer.environment, overlapping: true))
      .write(to: writer)
  }

  private func planned(_ members: [RemoteStackMember]) -> RemotePlannedStack {
    RemotePlannedStack(
      axis: nil, positioning: (alignment.horizontal.wire, alignment.vertical.wire),
      spacing: nil, sharesLeftoverRoom: false, members: members)
  }
}

/// Space, as SwiftUI's `Spacer`: in a stack it shares the leftover space, or with `length:` is a
/// fixed gap; the stack's automatic spacing leaves no gap beside it.
public struct RemoteSpacer: RemoteView, RemotePrimitive, RemoteStackMemberPlanning {
  public typealias Body = Never

  let length: RemoteFloat?
  let minLength: Double

  /// Flexible space, at least SwiftUI's default minimum (8 points) along the stack.
  public init() { self.init(minLength: nil) }

  /// Flexible space, at least `minLength` points along the stack, or SwiftUI's default minimum
  /// (8 points) when `nil`.
  ///
  /// The native Apple and Compose players account for the minimum when distributing space.
  /// AndroidX View applies the minimum after calculating each weight's share, so the stack can
  /// overflow when the spacer's share is smaller than its minimum.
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
  func stackMembers(
    along axis: RemoteAxis, in environment: RemoteEnvironmentValues, overlapping _: Bool
  ) -> [RemoteStackMember] {
    [RemoteStackMember(content: self, isFlexible: length == nil, edge: .spacer)]
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeSpacer(length: length, minLength: minLength)
  }
}
