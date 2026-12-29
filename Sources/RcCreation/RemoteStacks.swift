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
  /// Packed at the leading edge.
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
  /// Packed at the top.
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
public struct RemoteHStack<Content: RemoteStackContent>: RemoteView, RemotePrimitive {
  public typealias Body = Never

  let alignment: RemoteVerticalAlignment
  let spacing: Double?
  let distribution: RemoteHorizontalDistribution?
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's height.
  ///   - spacing: Points between adjacent children. `nil` is SwiftUI's own spacing for each pair,
  ///     and no gap under a `space…` distribution. Unlike SwiftUI, there is no gap beside a member
  ///     that may be absent while playing, or whose own side changes while playing. Each
  ///     `visible(if:)` counts on its own: write two views that take turns as one ``RemoteIf``
  ///     with an `else`. A gap may also be missing beside a ``RemoteZStack`` of a view and a stack,
  ///     or plain button, that holds only a spacer or empty stacks.
  ///   - distribution: Where the children sit when they leave width over. `nil` is the middle of
  ///     a `frame(width:height:)`, as in SwiftUI, else the leading edge.
  public init(
    alignment: RemoteVerticalAlignment = .center, spacing: Double? = nil,
    distribution: RemoteHorizontalDistribution? = nil,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing
    self.distribution = distribution
    self.content = content()
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    // An explicit spacing is `spacedBy`, or with flexible children each later child's leading
    // padding, as players measure weights without `spacedBy`. An automatic row writes gap boxes.
    let members = flexibleMembers(content, alongWidth: true)
    let weighted = members.weighted > 0
    // SwiftUI has no `space…` distribution, and a gap box would count as a child of one.
    let spacesAutomatically =
      spacing == nil && [nil, .leading, .center, .trailing].contains(distribution)
    let writtenSpacing = spacing ?? 0
    let spacedBy = weighted ? 0 : try writer.pixels(writtenSpacing)
    func writeRow(
      _ distribution: RemoteHorizontalDistribution, across alignment: RemoteVerticalAlignment
    ) throws(RemoteEncodingError) {
      let layout = RowLayout(
        componentId: componentID, animationId: IdEncoding.noId,
        horizontalPositioning: distribution.wire, verticalPositioning: alignment.wire,
        spacedBy: spacedBy)
      try writer.writeLayout(
        .rowLayout(layout), kind: .horizontalStack, content: content,
        rowGap: weighted ? writtenSpacing : 0, flexibleMembers: members,
        spacesAutomatically: spacesAutomatically)
    }
    guard distribution == nil, let frame = writer.centringFrame(alongWidth: true) else {
      return try writeRow(distribution ?? .leading, across: alignment)
    }
    // The stack centres one child itself, and several without a gap between them. At its edge they
    // keep one line, which in a frame that sets that axis too only a box centres.
    let isAtAnEdge = alignment != .center && frame == .onBothAxes
    guard members.children.mayBeSeveral, isAtAnEdge || spacedBy != 0 else {
      return try writeRow(
        .center, across: isAtAnEdge ? writer.waitingFramePlacing.vertical : alignment)
    }

    try writer.inCentringBox { () throws(RemoteEncodingError) in
      try writeRow(.leading, across: alignment)
    }
  }
}

/// Children one above another, as SwiftUI's `VStack` (a Compose `Column`).
public struct RemoteVStack<Content: RemoteStackContent>: RemoteView, RemotePrimitive {
  public typealias Body = Never

  let alignment: RemoteHorizontalAlignment
  let spacing: Double
  let distribution: RemoteVerticalDistribution?
  let content: Content

  /// - Parameters:
  ///   - alignment: Where each child sits across the stack's width.
  ///   - spacing: Points between adjacent children.
  ///   - distribution: Where the children sit when they leave height over. `nil` is the middle of
  ///     a `frame(width:height:)`, as in SwiftUI, else the top.
  public init(
    alignment: RemoteHorizontalAlignment = .center, spacing: Double = 0,
    distribution: RemoteVerticalDistribution? = nil,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing
    self.distribution = distribution
    self.content = content()
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    let members = flexibleMembers(content, alongWidth: false)
    let spacedBy = try writer.pixels(spacing)
    func writeColumn(
      _ distribution: RemoteVerticalDistribution, across alignment: RemoteHorizontalAlignment
    ) throws(RemoteEncodingError) {
      let layout = ColumnLayout(
        componentId: componentID, animationId: IdEncoding.noId,
        horizontalPositioning: alignment.wire, verticalPositioning: distribution.wire,
        spacedBy: spacedBy)
      try writer.writeLayout(
        .columnLayout(layout), kind: .verticalStack, content: content, flexibleMembers: members)
    }
    guard distribution == nil, let frame = writer.centringFrame(alongWidth: false) else {
      return try writeColumn(distribution ?? .top, across: alignment)
    }
    // The stack centres one child itself, and several without a gap between them. At its edge they
    // keep one line, which in a frame that sets that axis too only a box centres.
    let isAtAnEdge = alignment != .center && frame == .onBothAxes
    guard members.children.mayBeSeveral, isAtAnEdge || spacedBy != 0 else {
      return try writeColumn(
        .center, across: isAtAnEdge ? writer.waitingFramePlacing.horizontal : alignment)
    }

    try writer.inCentringBox { () throws(RemoteEncodingError) in
      try writeColumn(.top, across: alignment)
    }
  }
}

/// Children on top of each other, later ones in front, as SwiftUI's `ZStack` (a Compose `Box`).
public struct RemoteZStack<Content: RemoteView>: RemoteView, RemotePrimitive {
  public typealias Body = Never

  let alignment: RemoteAlignment
  let content: Content

  public init(
    alignment: RemoteAlignment = .center, @RemoteViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.content = content()
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeAlignedBox(alignment: alignment, kind: .zStack, content: content)
  }
}

/// Space. In a stack, `RemoteSpacer()` takes the space the other children leave, shared with any
/// other spacers and flex-weighted views; `RemoteSpacer(length:)` is a fixed gap along the stack.
public struct RemoteSpacer: RemoteView, RemotePrimitive, RemoteFlexWeightReporting {
  public typealias Body = Never

  /// A flexible spacer shares a stack's leftover space, as a flex-weighted child does.
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    length == nil ? .one : .oneFixed
  }

  let length: RemoteFloat?
  /// The least length a flexible spacer takes along its stack, in points.
  let minLength: Double
  /// A `Spacer()`'s minimum length along its stack when `minLength` is `nil`: the system's default
  /// spacing (Apple, `Spacer.init(minLength:)`), 8 points in a rendered SwiftUI `HStack` on iOS and
  /// macOS.
  static let defaultMinLength = RemoteSpacingEdges.standardSpacing

  /// Flexible space, at least SwiftUI's default minimum (8 points) along its stack (on both axes
  /// outside a row or column).
  public init() { self.init(minLength: nil) }

  /// Flexible space, at least `minLength` points (SwiftUI's 8 when `nil`) along its stack (both
  /// axes outside one) unless an exact `frame` fixes the axis or the stack has another flexible
  /// child. A negative or non-finite `minLength` makes `encode()` throw.
  public init(minLength: Double?) {
    length = nil
    self.minLength = minLength ?? Self.defaultMinLength
  }

  /// A gap of `length` points along the enclosing stack.
  public init(length: RemoteFloat) {
    self.length = length
    minLength = 0
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeSpacer(length: length, minLength: minLength)
  }
}
