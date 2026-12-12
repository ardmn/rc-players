#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import RcNativePlayerTestDocuments
  import SwiftUI

  /// The kinds of member whose edges meet a neighbour in a stack: each is tested beside squares and
  /// beside flexible members.
  enum StackPairKind: String, CaseIterable, Sendable {
    case square, paddedSquare, spacer, spacerWithoutMinimum, fixedSpacer, flexWeightView
    case nestedHStack, nestedVStack, nestedZStack, customBodyOfTwo, forEachOfTwo
    case environmentReaderOfTwo

    /// The member, painting `first` and, for kinds of two views, `second`.
    func member(_ first: ParityColor, _ second: ParityColor) -> StackMember {
      switch self {
      case .square: .square(first)
      case .paddedSquare: .paddedSquare(first)
      case .spacer: .spacer
      case .spacerWithoutMinimum: .spacerWithoutMinimum
      case .fixedSpacer: .fixedSpacer
      case .flexWeightView: .flexible(first, weight: 1)
      case .nestedHStack:
        .stack(
          ParityStack(axis: .horizontal, spacing: nil, members: [.square(first), .square(second)]))
      case .nestedVStack:
        .stack(
          ParityStack(axis: .vertical, spacing: nil, members: [.square(first), .square(second)]))
      case .nestedZStack: .zStack(under: first, over: second)
      case .customBodyOfTwo: .customBody(first, second)
      case .forEachOfTwo: .forEach(first, second)
      case .environmentReaderOfTwo: .environmentReader(first, second)
      }
    }

    /// Whether the member grows along its stack: a stack of such members leaves no room to
    /// distribute.
    var isFlexible: Bool { [.spacer, .spacerWithoutMinimum, .flexWeightView].contains(self) }
  }

  /// How many flexible members a stack has, and their weights.
  enum StackFlexibleMembers: String, CaseIterable, Sendable {
    case one, twoEqual, oneToThree

    /// The weights of the members before and after the pair kind; `nil` where there is none.
    var weights: (leading: Int, trailing: Int?) {
      switch self {
      case .one: (1, nil)
      case .twoEqual: (1, 1)
      case .oneToThree: (1, 3)
      }
    }
  }

  /// The spacings every axis of the matrix takes: SwiftUI's default, none, a positive one unlike
  /// SwiftUI's, and a negative one.
  enum StackSpacingMatrix {
    static let spacings: [Double?] = [nil, 0, 6, negativeSpacing]
    /// A spacing that overlaps neighbours by less than a square's side.
    static let negativeSpacing: Double = -4

    /// Each pair kind between two squares, on each axis, at each spacing.
    static let pairsBetweenSquares: [ParityStack] = ParityAxis.allCases.flatMap { axis in
      spacings.flatMap { spacing in
        StackPairKind.allCases.map { kind in
          ParityStack(
            axis: axis, spacing: spacing,
            members: [.square(.red), kind.member(.green, .blue), .square(.yellow)])
        }
      }
    }

    /// Each pair kind beside one or two flexible members, pairwise over the spacings. Spacers with
    /// 1:3 weights are left out: SwiftUI has no weights to share beside a spacer.
    static let pairsBesideFlexibleMembers: [ParityStack] = ParityAxis.allCases.flatMap { axis in
      StackPairKind.allCases.enumerated().flatMap { kindIndex, kind in
        StackFlexibleMembers.allCases.enumerated().compactMap { flexibleIndex, flexible in
          if flexible == .oneToThree && [.spacer, .spacerWithoutMinimum].contains(kind) {
            return nil
          }
          let weights = flexible.weights
          let trailing: StackMember =
            weights.trailing.map { .flexible(.yellow, weight: $0) } ?? .square(.yellow)
          return ParityStack(
            axis: axis, spacing: spacings[(kindIndex + flexibleIndex) % spacings.count],
            members: [
              .flexible(.red, weight: weights.leading), kind.member(.green, .blue), trailing,
            ])
        }
      }
    }

    /// Each pair kind that leaves room between two squares in a space-between stack, on each axis,
    /// at each spacing.
    static let pairsSpacedBetween: [ParityStack] = ParityAxis.allCases.flatMap { axis in
      spacings.flatMap { spacing in
        StackPairKind.allCases.filter { !$0.isFlexible }.map { kind in
          ParityStack(
            axis: axis, spacing: spacing, distribution: .spaceBetween,
            members: [.square(.red), kind.member(.green, .blue), .square(.yellow)])
        }
      }
    }
  }

  // MARK: - Conditionals

  /// Which members of three squares a play-time or constant condition shows.
  enum ConditionalShape: String, CaseIterable, Sendable {
    case first, middle, last, all, twoAdjacent
    /// The middle square, or a spacer when the condition is false.
    case squareElseSpacer
    /// The middle square, or a padded square when the condition is false.
    case squareElsePadded
    /// The middle square under a constant condition.
    case constantMiddle

    /// The three members, each condition reading `value`; `all` adds a fourth square that is
    /// always shown, so the stack never paints nothing.
    func members(shown value: Bool) -> [StackMember] {
      let squares: [ParityColor] = [.red, .green, .blue]
      func playTime(_ index: Int) -> ParityCondition {
        ParityCondition(variableName: "shown\(index)", isTrue: value, isPlayTime: true)
      }
      func conditional(_ index: Int) -> StackMember {
        .conditional(playTime(index), then: .square(squares[index]), otherwise: nil)
      }
      let conditionalIndices: Set<Int> =
        switch self {
        case .first: [0]
        case .middle: [1]
        case .last: [2]
        case .all: [0, 1, 2]
        case .twoAdjacent: [0, 1]
        case .squareElseSpacer, .squareElsePadded, .constantMiddle: []
        }
      let alwaysShown: [StackMember] = self == .all ? [.square(.yellow)] : []
      return squares.indices.map { index in
        if conditionalIndices.contains(index) { return conditional(index) }
        guard index == 1 else { return .square(squares[index]) }
        switch self {
        case .squareElseSpacer:
          return .conditional(playTime(index), then: .square(.green), otherwise: .spacer)
        case .squareElsePadded:
          return .conditional(
            playTime(index), then: .square(.green), otherwise: .paddedSquare(.yellow))
        case .constantMiddle:
          return .conditional(
            ParityCondition(variableName: "", isTrue: value, isPlayTime: false),
            then: .square(.green), otherwise: nil)
        default:
          return .square(squares[index])
        }
      } + alwaysShown
    }
  }

  enum ConditionalMatrix {
    /// The spacings conditionals are tested at: SwiftUI's default, and an explicit one a hidden
    /// member must also take away.
    static let spacings: [Double?] = [nil, 6]

    static let stacks: [ParityStack] = ParityAxis.allCases.flatMap { axis in
      spacings.flatMap { spacing in
        [true, false].flatMap { shown in
          ConditionalShape.allCases.map { shape in
            ParityStack(axis: axis, spacing: spacing, members: shape.members(shown: shown))
          }
        }
      }
    }
  }

  /// Play-time members at the edges of a stack nested in another: the outer stack spaces it from
  /// the edge member SwiftUI shows, and touches it where none is shown.
  enum NestedConditionalMatrix {
    /// Where the nested stack's play-time members sit.
    enum Position: String, CaseIterable, Sendable {
      /// A fixed spacer before a square, or after it.
      case first, last
      /// A single square, so the nested stack is empty while it is hidden.
      case all
    }

    static let spacings: [Double?] = [nil, 6]

    static let stacks: [ParityStack] = ParityAxis.allCases.flatMap { axis in
      ParityAxis.allCases.flatMap { nestedAxis in
        spacings.flatMap { spacing in
          Position.allCases.flatMap { position in
            [true, false].map { shown in
              let condition = ParityCondition(
                variableName: "shown", isTrue: shown, isPlayTime: true)
              let nested: [StackMember] =
                switch position {
                case .first:
                  [.conditional(condition, then: .fixedSpacer, otherwise: nil), .square(.green)]
                case .last:
                  [.square(.green), .conditional(condition, then: .fixedSpacer, otherwise: nil)]
                case .all: [.conditional(condition, then: .square(.green), otherwise: nil)]
                }
              let inner = ParityStack(axis: nestedAxis, spacing: nil, members: nested)
              return ParityStack(
                axis: axis, spacing: spacing,
                members: [.square(.red), .stack(inner), .square(.blue)])
            }
          }
        }
      }
    }
  }

  // MARK: - Text

  /// Text cells: the gap between a text and its neighbour, which SwiftUI sets from the text's
  /// typography.
  enum TextGapMatrix {
    static let styles: [ParityTextStyle] = [
      .body, .largeTitle, .title, .caption, .footnote, .system(size: 12), .system(size: 20),
      .system(size: 40),
    ]

    private static func text(
      _ style: ParityTextStyle, _ color: ParityColor,
      _ decoration: ParityTextDecoration = .none
    ) -> StackMember {
      .text(style, color, decoration)
    }

    static let stacks: [ParityStack] =
      styles.flatMap { style in
        [
          [StackMember.square(.red), text(style, .green)],
          [text(style, .red), .square(.green)],
          [text(style, .red), text(style, .green)],
        ].map { ParityStack(axis: .vertical, spacing: nil, members: $0) }
      }
      + [
        [text(.body, .red, .padded), text(.body, .green)],
        [text(.body, .red), text(.body, .green, .padded)],
        [text(.body, .red, .framed), text(.body, .green)],
        [text(.largeTitle, .red), text(.caption, .green)],
      ].map { ParityStack(axis: .vertical, spacing: nil, members: $0) }
      + [
        [StackMember.square(.red), text(.body, .green)],
        [text(.body, .red), .square(.green)],
        [text(.body, .red), text(.body, .green)],
      ].map { ParityStack(axis: .horizontal, spacing: nil, members: $0) }
  }

  // MARK: - Random trees

  /// Stacks of random members nested up to ``maximumDepth`` deep, each colour used once.
  enum RandomStackTrees {
    /// The seed of every run: change it only together with a reason in the commit.
    static let seed: UInt64 = 65
    static let count = 40
    /// Stack levels, the root included.
    static let maximumDepth = 3
    /// The fewest and most members a generated stack has.
    static let memberCounts = 2...3

    @MainActor static let stacks: [ParityStack] = {
      var generator = SplitMix64(seed: seed)
      var stacks: [ParityStack] = []
      while stacks.count < count {
        var colors = ParityColor.allCases
        let stack = randomStack(depth: 1, colors: &colors, generator: &generator)
        // A tree that paints nothing has no geometry to compare.
        if colors.count < ParityColor.allCases.count && fitsTheFixture(stack) {
          stacks.append(stack)
        }
      }
      return stacks
    }()

    /// Whether SwiftUI's ideal size of `stack` fits the fixture. An overflowing tree compares
    /// overflow (SwiftUI centres it, Compose constrains it), not spacing, so it is skipped.
    @MainActor private static func fitsTheFixture(_ stack: ParityStack) -> Bool {
      guard #available(iOS 16, macOS 13, *) else { return true }  // lint-ok: OS versions

      let renderer = ImageRenderer(content: SwiftUIStack(stack: stack).fixedSize())
      renderer.scale = 1
      guard let image = renderer.cgImage else { return false }
      let isHorizontal = stack.axis == .horizontal
      let along = CGFloat(isHorizontal ? image.width : image.height)
      let across = CGFloat(isHorizontal ? image.height : image.width)
      return along <= StackSpacingMetrics.stackLength && across <= StackSpacingMetrics.fixtureDepth
    }

    /// The kinds that paint nothing, picked for one member in ``gapKindOdds``.
    private static let gapKinds: [StackPairKind] = [.spacer, .spacerWithoutMinimum, .fixedSpacer]
    private static let gapKindOdds = 4
    /// The kinds that paint, each the colours it needs.
    private static let paintingKinds = StackPairKind.allCases.filter {
      !$0.isFlexible && !gapKinds.contains($0)
    }

    private static func randomStack(
      depth: Int, colors: inout [ParityColor], generator: inout SplitMix64
    ) -> ParityStack {
      let axis = ParityAxis.allCases.randomElement(using: &generator) ?? .vertical
      let spacing = StackSpacingMatrix.spacings.randomElement(using: &generator) ?? nil
      let memberCount = Int.random(in: memberCounts, using: &generator)
      let members = (0..<memberCount).map { _ in
        randomMember(depth: depth, colors: &colors, generator: &generator)
      }
      return ParityStack(axis: axis, spacing: spacing, members: members)
    }

    /// A nested stack, a member that paints the next unused colours, or, one time in
    /// ``gapKindOdds`` and once the colours run out, a spacer.
    private static func randomMember(
      depth: Int, colors: inout [ParityColor], generator: inout SplitMix64
    ) -> StackMember {
      if depth < maximumDepth && !colors.isEmpty && Bool.random(using: &generator) {
        return .stack(randomStack(depth: depth + 1, colors: &colors, generator: &generator))
      }
      let paints = Int.random(in: 0..<gapKindOdds, using: &generator) != 0
      let kind =
        (paints ? paintingKinds : gapKinds).randomElement(using: &generator) ?? .fixedSpacer
      let member = kind.member(colors.first ?? .red, colors.dropFirst().first ?? .red)
      guard member.colors.count <= colors.count else { return .fixedSpacer }

      colors.removeFirst(member.colors.count)
      return member
    }
  }
#endif
