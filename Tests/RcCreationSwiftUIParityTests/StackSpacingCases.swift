#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import RcCreation
  import SwiftUI

  /// The axis a parity stack lays its members along.
  enum ParityAxis: String, Sendable, CaseIterable {
    case horizontal = "H"
    case vertical = "V"

    var swiftUI: Axis { self == .horizontal ? .horizontal : .vertical }
  }

  /// How a stack places its members along its axis when they leave room.
  enum ParityDistribution: String, Sendable {
    /// SwiftUI's own: the members packed together, centred.
    case packed
    /// First member at the start, last at the end, the room left shared equally between pairs.
    case spaceBetween
  }

  /// A condition a member is shown under: `isTrue` while authoring for a constant, or the default of
  /// a play-time Bool variable named `variableName`.
  struct ParityCondition: Sendable {
    let variableName: String
    let isTrue: Bool
    let isPlayTime: Bool
  }

  /// A text style both renderers name the same way.
  enum ParityTextStyle: Sendable, CustomStringConvertible {
    case body, largeTitle, title, caption, footnote
    case system(size: CGFloat)

    var description: String {
      switch self {
      case .body: "body"
      case .largeTitle: "largeTitle"
      case .title: "title"
      case .caption: "caption"
      case .footnote: "footnote"
      case .system(let size): "system\(Int(size))"
      }
    }

    var swiftUI: Font {
      switch self {
      case .body: .body
      case .largeTitle: .largeTitle
      case .title: .title
      case .caption: .caption
      case .footnote: .footnote
      case .system(let size): .system(size: size)
      }
    }

    var remote: RemoteFont {
      switch self {
      case .body: .body
      case .largeTitle: .largeTitle
      case .title: .title
      case .caption: .caption
      case .footnote: .footnote
      case .system(let size): .system(size: Double(size))
      }
    }
  }

  /// The states of a switch in a parity stack.
  enum SwitchedState: String, RemoteStateValue, CustomStringConvertible {
    case empty, square

    var description: String { rawValue }
  }

  /// What sits between a text and the coloured background that shows where it is laid out.
  enum ParityTextDecoration: String, Sendable {
    /// The background straight on the text: it keeps the text's spacing.
    case none
    /// Padding inside the background.
    case padded
    /// A fixed-width frame inside the background.
    case framed
  }

  /// One member of a parity stack, described once and written both as SwiftUI and as RcCreation.
  indirect enum StackMember: Sendable, CustomStringConvertible {
    case square(ParityColor)
    case paddedSquare(ParityColor)
    /// `Spacer()`.
    case spacer
    /// `Spacer(minLength: 0)`.
    case spacerWithoutMinimum
    /// A spacer of exactly ``StackSpacingMetrics/fixedSpacerLength`` along the axis.
    case fixedSpacer
    /// A colour that takes `weight` shares of the room the stack leaves along its axis.
    case flexible(ParityColor, weight: Int)
    case stack(ParityStack)
    /// A z-stack of a large square under a small one.
    case zStack(under: ParityColor, over: ParityColor)
    /// A custom view whose body is two squares.
    case customBody(ParityColor, ParityColor)
    /// A for-each over two squares.
    case forEach(ParityColor, ParityColor)
    /// An environment reader whose content is two squares.
    case environmentReader(ParityColor, ParityColor)
    case text(ParityTextStyle, ParityColor, ParityTextDecoration)
    case conditional(ParityCondition, then: StackMember, otherwise: StackMember?)

    var description: String {
      switch self {
      case .square(let color): "sq(\(color.rawValue))"
      case .paddedSquare(let color): "pad(\(color.rawValue))"
      case .spacer: "spacer"
      case .spacerWithoutMinimum: "spacer0"
      case .fixedSpacer: "spacerLen"
      case .flexible(let color, let weight): "flex\(weight)(\(color.rawValue))"
      case .stack(let stack): stack.description
      case .zStack(let under, let over): "Z[\(under.rawValue),\(over.rawValue)]"
      case .customBody(let first, let second): "body[\(first.rawValue),\(second.rawValue)]"
      case .forEach(let first, let second): "forEach[\(first.rawValue),\(second.rawValue)]"
      case .environmentReader(let first, let second):
        "envReader[\(first.rawValue),\(second.rawValue)]"
      case .text(let style, let color, let decoration):
        "text.\(style)\(decoration == .none ? "" : ".\(decoration.rawValue)")(\(color.rawValue))"
      case .conditional(let condition, let then, let otherwise):
        "if\(condition.isPlayTime ? "Var" : "Const")(\(condition.isTrue))[\(then)"
          + (otherwise.map { " else \($0)" } ?? "") + "]"
      }
    }

    /// The colours this member shows, in the order it lays them out.
    var colors: [ParityColor] {
      switch self {
      case .square(let color), .paddedSquare(let color), .flexible(let color, _),
        .text(_, let color, _):
        [color]
      case .spacer, .spacerWithoutMinimum, .fixedSpacer: []
      case .stack(let stack): stack.members.flatMap(\.colors)
      case .zStack(let under, let over): [under, over]
      case .customBody(let first, let second), .forEach(let first, let second),
        .environmentReader(let first, let second):
        [first, second]
      case .conditional(let condition, let then, let otherwise):
        condition.isTrue ? then.colors : (otherwise?.colors ?? [])
      }
    }

    /// The weight of a flexible member, `nil` for any other.
    var flexWeight: Int? {
      if case .flexible(_, let weight) = self { weight } else { nil }
    }
  }

  /// A horizontal or vertical stack of members.
  struct ParityStack: Sendable, CustomStringConvertible {
    let axis: ParityAxis
    let spacing: Double?
    var distribution: ParityDistribution = .packed
    let members: [StackMember]

    var description: String {
      let spacingName = spacing.map { "\(Int($0))" } ?? "nil"
      let distributionName = distribution == .packed ? "" : ",\(distribution.rawValue)"
      return "\(axis.rawValue)(\(spacingName)\(distributionName))["
        + members.map(\.description).joined(separator: ",") + "]"
    }

    /// Whether SwiftUI needs ``WeightedReferenceStack`` to share the room: flexible members with
    /// different weights.
    var hasUnequalWeights: Bool { Set(members.compactMap(\.flexWeight)).count > 1 }
  }

  /// The lengths every generated fixture uses, in points.
  enum StackSpacingMetrics {
    /// A square member's side.
    static let side: CGFloat = 10
    /// The padding around a padded square: unlike any SwiftUI spacing.
    static let padding: CGFloat = 5
    /// A fixed spacer's length: unlike any SwiftUI spacing.
    static let fixedSpacerLength: CGFloat = 12
    /// The z-stack's squares: the small one leaves a ring of the large one visible.
    static let zStackUnderSide: CGFloat = 14
    static let zStackOverSide: CGFloat = 6
    /// The padding inside a padded text's background.
    static let textPadding: CGFloat = 3
    /// The width of a framed text's frame: wider than the text at every style the cells use.
    static let textFrameWidth: CGFloat = 80
    /// The words every text member shows: one ascender, one descender.
    static let textContent = "Ag"
    /// A stack's length along its axis: room for spacers and flexible members to grow.
    static let stackLength: CGFloat = 140
    /// The fixture's length along the stack's axis, and across it.
    static let fixtureLength: CGFloat = 160
    static let fixtureDepth: CGFloat = 60
  }

  // MARK: - SwiftUI

  /// The weight a ``WeightedReferenceStack`` gives a subview; 0 for a fixed one.
  @available(iOS 16, macOS 13, *)
  struct FlexWeightKey: LayoutValueKey {
    static let defaultValue = 0
  }

  /// A view whose body is two squares: SwiftUI lays them out as two stack members.
  struct SwiftUICustomBodyOfTwo: View {
    let first: ParityColor
    let second: ParityColor

    var body: some View {
      first.swiftUI.frame(width: StackSpacingMetrics.side, height: StackSpacingMetrics.side)
      second.swiftUI.frame(width: StackSpacingMetrics.side, height: StackSpacingMetrics.side)
    }
  }

  /// Two squares under an environment value, as `RemoteEnvironmentReader` reads one.
  struct SwiftUIEnvironmentReader: View {
    @Environment(\.layoutDirection) private var layoutDirection
    let first: ParityColor
    let second: ParityColor

    var body: some View {
      first.swiftUI.frame(width: StackSpacingMetrics.side, height: StackSpacingMetrics.side)
      second.swiftUI.frame(width: StackSpacingMetrics.side, height: StackSpacingMetrics.side)
    }
  }

  @available(iOS 16, macOS 13, *)
  struct SwiftUIStackMember: View {
    let member: StackMember
    /// The axis of the stack the member sits in.
    let axis: ParityAxis

    private typealias Metrics = StackSpacingMetrics

    var body: some View {
      switch member {
      case .square(let color):
        color.swiftUI.frame(width: Metrics.side, height: Metrics.side)
      case .paddedSquare(let color):
        color.swiftUI.frame(width: Metrics.side, height: Metrics.side).padding(Metrics.padding)
      case .spacer:
        Spacer()
      case .spacerWithoutMinimum:
        Spacer(minLength: 0)
      case .fixedSpacer:
        if axis == .horizontal {
          Spacer().frame(width: Metrics.fixedSpacerLength)
        } else {
          Spacer().frame(height: Metrics.fixedSpacerLength)
        }
      case .flexible(let color, let weight):
        if axis == .horizontal {
          color.swiftUI.frame(height: Metrics.side).frame(maxWidth: .infinity)
            .layoutValue(key: FlexWeightKey.self, value: weight)
        } else {
          color.swiftUI.frame(width: Metrics.side).frame(maxHeight: .infinity)
            .layoutValue(key: FlexWeightKey.self, value: weight)
        }
      case .stack(let stack):
        SwiftUIStack(stack: stack)
      case .zStack(let under, let over):
        ZStack {
          under.swiftUI.frame(width: Metrics.zStackUnderSide, height: Metrics.zStackUnderSide)
          over.swiftUI.frame(width: Metrics.zStackOverSide, height: Metrics.zStackOverSide)
        }
      case .customBody(let first, let second):
        SwiftUICustomBodyOfTwo(first: first, second: second)
      case .forEach(let first, let second):
        ForEach([first, second], id: \.self) { color in
          color.swiftUI.frame(width: Metrics.side, height: Metrics.side)
        }
      case .environmentReader(let first, let second):
        SwiftUIEnvironmentReader(first: first, second: second)
      case .text(let style, let color, let decoration):
        switch decoration {
        case .none:
          Text(Metrics.textContent).font(style.swiftUI).background(color.swiftUI)
        case .padded:
          Text(Metrics.textContent).font(style.swiftUI).padding(Metrics.textPadding)
            .background(color.swiftUI)
        case .framed:
          Text(Metrics.textContent).font(style.swiftUI).frame(width: Metrics.textFrameWidth)
            .background(color.swiftUI)
        }
      case .conditional(let condition, let then, let otherwise):
        if condition.isTrue {
          SwiftUIStackMember(member: then, axis: axis)
        } else if let otherwise {
          SwiftUIStackMember(member: otherwise, axis: axis)
        }
      }
    }
  }

  /// The members of a stack, each one a member of the stack around them.
  @available(iOS 16, macOS 13, *)
  struct SwiftUIStackMembers: View {
    let members: [StackMember]
    let axis: ParityAxis

    var body: some View {
      ForEach(members.indices, id: \.self) { index in
        SwiftUIStackMember(member: members[index], axis: axis)
      }
    }
  }

  /// A parity stack written with SwiftUI's own stacks, or with a reference layout where SwiftUI has
  /// no stack for it (unequal weights, space-between).
  @available(iOS 16, macOS 13, *)
  struct SwiftUIStack: View {
    let stack: ParityStack

    var body: some View {
      let spacing = stack.spacing.map { CGFloat($0) }
      let members = SwiftUIStackMembers(members: stack.members, axis: stack.axis)
      if stack.distribution == .spaceBetween {
        SpaceBetweenReferenceStack(axis: stack.axis.swiftUI, spacing: spacing) { members }
      } else if stack.hasUnequalWeights {
        WeightedReferenceStack(axis: stack.axis.swiftUI, spacing: spacing) { members }
      } else if stack.axis == .horizontal {
        HStack(spacing: spacing) { members }
      } else {
        VStack(spacing: spacing) { members }
      }
    }
  }

  // MARK: - RcCreation

  struct RemoteCustomBodyOfTwo: RemoteView {
    let first: ParityColor
    let second: ParityColor

    var body: some RemoteView {
      first.remote.frame(
        width: RemoteFloat(StackSpacingMetrics.side), height: RemoteFloat(StackSpacingMetrics.side))
      second.remote.frame(
        width: RemoteFloat(StackSpacingMetrics.side), height: RemoteFloat(StackSpacingMetrics.side))
    }
  }

  struct RemoteParityMember: RemoteView {
    let member: StackMember
    /// The axis of the stack the member sits in.
    let axis: ParityAxis

    private typealias Metrics = StackSpacingMetrics
    private static let side = RemoteFloat(Metrics.side)

    var body: some RemoteView {
      switch member {
      case .square(let color):
        color.remote.frame(width: Self.side, height: Self.side)
      case .paddedSquare(let color):
        color.remote.frame(width: Self.side, height: Self.side).padding(
          RemoteFloat(Metrics.padding))
      case .spacer:
        RemoteSpacer()
      case .spacerWithoutMinimum:
        RemoteSpacer(minLength: 0)
      case .fixedSpacer:
        RemoteSpacer(length: RemoteFloat(Metrics.fixedSpacerLength))
      case .flexible(let color, _):
        // `RemoteStack` writes flexible members itself (`flexWeight` is stack content, not a
        // view); no case puts one elsewhere.
        color.remote
      case .stack(let stack):
        RemoteStack(stack: stack)
      case .zStack(let under, let over):
        RemoteZStack {
          under.remote.frame(
            width: RemoteFloat(Metrics.zStackUnderSide),
            height: RemoteFloat(Metrics.zStackUnderSide))
          over.remote.frame(
            width: RemoteFloat(Metrics.zStackOverSide), height: RemoteFloat(Metrics.zStackOverSide))
        }
      case .customBody(let first, let second):
        RemoteCustomBodyOfTwo(first: first, second: second)
      case .forEach(let first, let second):
        RemoteForEach(0..<2) { index in
          (index == 0 ? first : second).remote.frame(width: Self.side, height: Self.side)
        }
      case .environmentReader(let first, let second):
        RemoteEnvironmentReader { _ in
          first.remote.frame(width: Self.side, height: Self.side)
          second.remote.frame(width: Self.side, height: Self.side)
        }
      case .text(let style, let color, let decoration):
        switch decoration {
        case .none:
          RemoteText(Metrics.textContent).font(style.remote).background(color.remote)
        case .padded:
          RemoteText(Metrics.textContent).font(style.remote)
            .padding(RemoteFloat(Metrics.textPadding)).background(color.remote)
        case .framed:
          RemoteText(Metrics.textContent).font(style.remote)
            .frame(width: RemoteFloat(Metrics.textFrameWidth)).background(color.remote)
        }
      case .conditional(let condition, let then, let otherwise):
        RemoteIf(Self.shown(under: condition)) {
          RemoteParityMember(member: then, axis: axis)
        } else: {
          if let otherwise { RemoteParityMember(member: otherwise, axis: axis) }
        }
      }
    }

    /// A play-time Bool variable for a play-time condition, a constant otherwise.
    private static func shown(under condition: ParityCondition) -> RemoteBool {
      condition.isPlayTime
        ? RemoteBool(RemoteVariable(condition.variableName, default: condition.isTrue))
        : RemoteBool(condition.isTrue)
    }
  }

  struct RemoteStack: RemoteView {
    let stack: ParityStack

    /// The most members a stack may have: the cases ``members()`` writes out.
    static let maximumCount = 6

    var body: some RemoteView {
      switch (stack.axis, stack.distribution) {
      case (.horizontal, .packed):
        RemoteHStack(spacing: stack.spacing) { members() }
      case (.horizontal, .spaceBetween):
        RemoteHStack(spacing: stack.spacing, distribution: .spaceBetween) { members() }
      case (.vertical, .packed):
        RemoteVStack(spacing: stack.spacing) { members() }
      case (.vertical, .spaceBetween):
        RemoteVStack(spacing: stack.spacing, distribution: .spaceBetween) { members() }
      }
    }

    /// Writes each member straight into the stack: a loop would put every case through
    /// `RemoteForEach`, which is itself a cell of the matrix.
    @RemoteViewBuilder private func members() -> some RemoteStackContent {
      switch stack.members.count {
      case 1:
        member(0)
      case 2:
        member(0)
        member(1)
      case 3:
        member(0)
        member(1)
        member(2)
      case 4:
        member(0)
        member(1)
        member(2)
        member(3)
      case 5:
        member(0)
        member(1)
        member(2)
        member(3)
        member(4)
      default:
        member(0)
        member(1)
        member(2)
        member(3)
        member(4)
        member(5)
      }
    }

    /// A flexible member as stack content with its weight; any other as a view.
    @RemoteViewBuilder private func member(_ index: Int) -> some RemoteStackContent {
      let member = stack.members[index]
      if let weight = member.flexWeight {
        flexible(member, weight: weight)
      } else {
        RemoteParityMember(member: member, axis: stack.axis)
      }
    }

    private func flexible(_ member: StackMember, weight: Int)
      -> RemoteFlexWeightedContent<RemoteModifiedContent<RemoteColor>>
    {
      let side = RemoteFloat(StackSpacingMetrics.side)
      let color = member.colors.first?.remote ?? RemoteColor.red
      return stack.axis == .horizontal
        ? color.frame(height: side).flexWeight(Double(weight))
        : color.frame(width: side).flexWeight(Double(weight))
    }
  }

  // MARK: - Fixtures

  extension ParityFixture {
    /// `stack` in a fixture, written once for SwiftUI and once for RcCreation.
    init(
      stack: ParityStack, length: CGFloat = StackSpacingMetrics.stackLength
    ) {
      precondition(stack.members.count <= RemoteStack.maximumCount)
      let isHorizontal = stack.axis == .horizontal
      let along = StackSpacingMetrics.fixtureLength
      let across = StackSpacingMetrics.fixtureDepth
      self.init(
        stack.description, width: isHorizontal ? along : across,
        height: isHorizontal ? across : along
      ) {
        if #available(iOS 16, macOS 13, *) {  // lint-ok: OS versions
          SwiftUIStackInLength(stack: stack, length: length)
        }
      } remote: {
        RemoteStackInLength(stack: stack, length: length)
      }
    }
  }

  extension ParityStack {
    /// Whether the stack takes all the length it is offered. Only such a stack gets a length: a
    /// frame places a stack differently in SwiftUI (centred) and RcCreation (at the start).
    var growsAlongItsAxis: Bool {
      distribution == .spaceBetween || members.contains { $0.grows(along: axis) }
    }
  }

  extension StackMember {
    /// Whether the member grows along `axis`, the axis of the stack it sits in.
    func grows(along axis: ParityAxis) -> Bool {
      switch self {
      case .spacer, .spacerWithoutMinimum, .flexible: true
      case .stack(let stack): stack.axis == axis && stack.growsAlongItsAxis
      case .conditional(let condition, let then, let otherwise):
        condition.isTrue ? then.grows(along: axis) : (otherwise?.grows(along: axis) ?? false)
      default: false
      }
    }
  }

  /// A stack, `length` long along its axis when it grows along it.
  @available(iOS 16, macOS 13, *)
  struct SwiftUIStackInLength: View {
    let stack: ParityStack
    let length: CGFloat

    var body: some View {
      switch (stack.growsAlongItsAxis, stack.axis) {
      case (false, _): SwiftUIStack(stack: stack)
      case (true, .horizontal): SwiftUIStack(stack: stack).frame(width: length)
      case (true, .vertical): SwiftUIStack(stack: stack).frame(height: length)
      }
    }
  }

  /// A stack, `length` long along its axis when it grows along it.
  struct RemoteStackInLength: RemoteView {
    let stack: ParityStack
    let length: CGFloat

    var body: some RemoteView {
      switch (stack.growsAlongItsAxis, stack.axis) {
      case (false, _): RemoteStack(stack: stack)
      case (true, .horizontal): RemoteStack(stack: stack).frame(width: RemoteFloat(length))
      case (true, .vertical): RemoteStack(stack: stack).frame(height: RemoteFloat(length))
      }
    }
  }
#endif
