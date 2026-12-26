#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation

  /// Rows of 1–6 members, containers of containers nested up to 3 deep. Views of automatic stacks
  /// take paddings and frames; play-time members stand in every automatic stack.
  struct SpacingRowGenerator {
    var random: SplitMix64
    private var nextColour = 0

    private static let memberCounts = 1...6
    private static let nestedMemberCounts = 1...3
    private static let deepestNesting = 3
    /// The most painted leaves in a row: it keeps every row inside the document and the palette.
    private static let leafBudget = 18
    private static let scrollingRowCounts = 2...3
    /// How often a nested automatic row ends, or starts, with a spacer.
    private static let trailingSpacerPercent = 50
    private static let leadingSpacerPercent = 20
    private static let explicitSpacings: [Double] = [0, 6]
    private static let explicitRowPercent = 25
    private static let conditionalPercent = 50
    private static let flexibleWeights = [1, 3]
    private static let modifiedPercent = 35
    private static let chainOfTwoPercent = 40
    /// The views a padding or a frame wraps: each is one painted subview, empty stacks have no area.
    private static let modifiableKinds: [SpacingMember.Kind] = [
      .square, .canvas, .image, .text, .paddedText, .roundedText, .spacer, .row, .column, .zStack,
      .roundedRow, .button,
    ]

    /// Members of fixed size: all an explicit row holds, as gaps beside a flexible member in one
    /// are a later change.
    private static let rigidKinds: [SpacingMember.Kind] = [.square, .canvas, .image, .text]
    private static let leafKinds: [SpacingMember.Kind] = [
      .square, .square, .square, .canvas, .image, .text, .text, .paddedText, .roundedText,
      .spacer, .spacer, .flexible, .emptyRow, .emptyZStack, .ifFalse, .ifElse,
      .titleColumn, .scrollView,
    ]
    private static let groupKinds: [SpacingMember.Kind] = [
      .row, .row, .column, .column, .zStack, .zStack, .customPair, .forEach, .roundedRow,
      .button,
    ]
    private static let playTimeKinds: [SpacingMember.Kind] = [
      .visibleIf, .ifWithoutElse, .conditionalSpacer,
    ]
    private static let outerKinds: [SpacingMember.Kind] = [
      .paddedSpacer, .paddedRowEndingInSpacer, .spacerColumn, .filledRowEndingInSpacer,
    ]
    /// What a `VStack` or `ZStack` holds besides spacers.
    private static let stackedKinds: [SpacingMember.Kind] = [
      .square, .text, .row, .row, .roundedRow, .emptyRow, .emptyZStack,
    ]
    /// How often a stack holds one spacer and nothing else.
    private static let loneSpacerPercent = 10

    init(random: SplitMix64) { self.random = random }

    mutating func row() -> SpacingRow {
      nextColour = 0
      return row(depth: 1, counts: Self.memberCounts, inAnExplicitRow: false)
    }

    /// A row nested in an explicit one stays rigid too: a flexible one would be a flexible member
    /// of the explicit row.
    private mutating func row(depth: Int, counts: ClosedRange<Int>, inAnExplicitRow: Bool = false)
      -> SpacingRow
    {
      let isExplicit = !inAnExplicitRow && random.chance(Self.explicitRowPercent / depth)
      let onlyRigid = isExplicit || inAnExplicitRow
      let spacing = isExplicit ? random.element(of: Self.explicitSpacings) : nil
      let count = random.int(in: counts)
      let members = (0..<count).map { _ in
        member(depth: depth, inColumn: false, onlyRigid: onlyRigid)
      }
      guard depth > 1 && spacing == nil && !inAnExplicitRow else {
        return SpacingRow(spacing: spacing, members: members)
      }
      return SpacingRow(spacing: nil, members: spacerEdges(around: members))
    }

    private mutating func spacerEdges(around members: [SpacingMember]) -> [SpacingMember] {
      var result = members
      if random.chance(Self.trailingSpacerPercent) {
        result.append(.spacer(.flexible, colour(), inColumn: false))
      }
      if random.chance(Self.leadingSpacerPercent) {
        result.insert(.spacer(.flexible, colour(), inColumn: false), at: 0)
      }
      return result
    }

    private mutating func colour() -> Int {
      defer { nextColour += 1 }
      return nextColour
    }

    private mutating func member(depth: Int, inColumn: Bool, onlyRigid: Bool) -> SpacingMember {
      var kinds = onlyRigid ? Self.rigidKinds : Self.leafKinds
      let hasRoom = nextColour < Self.leafBudget
      if depth < Self.deepestNesting && hasRoom {
        // An explicit row nests an automatic one, and the reverse.
        kinds += onlyRigid ? [.row] : Self.groupKinds
      }
      // Hidden views paint nothing, so inside a container their width could not be read back.
      if !onlyRigid { kinds += Self.playTimeKinds }
      if depth == 1 && !onlyRigid { kinds += Self.outerKinds + [.scrollingRow, .hidden] }
      let kind = random.element(of: kinds)
      if onlyRigid && kind == .row {
        return .row(
          row(depth: depth + 1, counts: Self.nestedMemberCounts, inAnExplicitRow: true))
      }
      let member = member(of: kind, depth: depth, inColumn: inColumn)
      return onlyRigid ? member : modified(member)
    }

    private mutating func modified(_ member: SpacingMember) -> SpacingMember {
      // A `ZStack` of one spacer is flat in a row, so a frame's height makes it seen; views that
      // paint nothing are left to the rule tests, as their width could not be read back.
      var isFlat = false
      if case .zStack(let members) = member { isFlat = members.map(\.kind) == [.spacer] }
      guard Self.modifiableKinds.contains(member.kind), !member.units.isUnpainted,
        nextColour < SpacingPalette.count, isFlat || random.chance(Self.modifiedPercent)
      else { return member }
      let count = random.chance(Self.chainOfTwoPercent) ? 2 : 1
      var modifiers = (0..<count).map { _ in random.element(of: SpacingModifier.allCases) }
      if isFlat { modifiers = [modifiers[0], .height] }
      return .modified(member, modifiers, colour())
    }

    private mutating func member(of kind: SpacingMember.Kind, depth: Int, inColumn: Bool)
      -> SpacingMember
    {
      switch kind {
      case .square: return .square(colour())
      case .canvas: return .canvas(colour())
      case .image: return .image(colour())
      case .text:
        return .text(random.element(of: SpacingMember.TextStyle.allCases), colour())
      case .paddedText: return .paddedText(colour())
      case .roundedText: return .roundedText(colour())
      case .hidden: return .hidden(colour())
      case .spacer:
        let spacer = random.element(of: SpacingMember.SpacerKind.allCases)
        return .spacer(spacer, colour(), inColumn: inColumn)
      case .flexible: return .flexible(weight: random.element(of: Self.flexibleWeights), colour())
      case .row: return .row(row(depth: depth + 1, counts: Self.nestedMemberCounts))
      case .column: return .column(stacked(depth: depth + 1, inColumn: true))
      case .zStack: return .zStack(stacked(depth: depth + 1, inColumn: nil))
      case .roundedRow:
        var content = row(depth: depth + 1, counts: Self.nestedMemberCounts)
        // RcCreation paints the background of a row with nothing to draw across the document.
        if content.members.allSatisfy(\.units.isUnpainted) {
          content = SpacingRow(
            spacing: content.spacing, members: [.square(colour())] + content.members)
        }
        return .roundedRow(content, colour())
      case .button:
        let label: SpacingMember =
          random.chance(Self.trailingSpacerPercent)
          ? .row(spacerLabel()) : .text(.body, colour())
        return .button(label)
      case .titleColumn: return .titleColumn(colour(), colour())
      case .scrollView:
        return .scrollView(
          horizontal: random.chance(Self.trailingSpacerPercent),
          holdsSpacer: random.chance(Self.trailingSpacerPercent), colour())
      case .scrollingRow:
        let count = random.int(in: Self.scrollingRowCounts)
        let members = (0..<count).map { _ in
          member(
            of: random.element(of: Self.rigidKinds), depth: depth + 1, inColumn: false)
        }
        return .scrollingRow(SpacingRow(spacing: nil, members: members), colour())
      case .filledRowEndingInSpacer: return .filledRowEndingInSpacer(colour(), colour())
      case .customPair:
        return .customPair([pairMember(inColumn: inColumn), pairMember(inColumn: inColumn)])
      case .forEach:
        return .forEach([pairMember(inColumn: inColumn), pairMember(inColumn: inColumn)])
      case .emptyRow: return .emptyRow
      case .emptyZStack: return .emptyZStack
      case .ifFalse: return .ifFalse(colour())
      case .ifElse: return .ifElse(colour(), colour())
      case .visibleIf: return .visibleIf(colour())
      case .ifWithoutElse: return .ifWithoutElse(colour())
      case .conditionalSpacer:
        // A flexible spacer under an `if` shares no space in a row, a separate bug.
        let fixed = SpacingMember.spacer(.fixedLength, colour(), inColumn: inColumn)
        return .conditionalSpacer(fixed)
      case .paddedSpacer: return .paddedSpacer(colour())
      case .paddedRowEndingInSpacer: return .paddedRowEndingInSpacer(colour(), colour())
      case .spacerColumn: return .spacerColumn(colour())
      case .modified: preconditionFailure("A modifier wraps a member of another kind")
      }
    }

    private mutating func pairMember(inColumn: Bool) -> SpacingMember {
      let spacer = random.element(of: SpacingMember.SpacerKind.allCases)
      return random.element(of: [
        .square(colour()), .text(.body, colour()), .spacer(spacer, colour(), inColumn: inColumn),
      ])
    }

    /// `HStack { Spacer(); text; Spacer() }`, a button's label.
    private mutating func spacerLabel() -> SpacingRow {
      SpacingRow(
        spacing: nil,
        members: [
          .spacer(.flexible, colour(), inColumn: false), .text(.body, colour()),
          .spacer(.flexible, colour(), inColumn: false),
        ])
    }

    /// The members of a `VStack` or, with no `inColumn`, a `ZStack`: squares, text, spacers, rows
    /// and, while there is room, stacks again.
    private mutating func stacked(depth: Int, inColumn: Bool?) -> [SpacingMember] {
      var kinds = Self.stackedKinds
      if depth < Self.deepestNesting && nextColour < Self.leafBudget {
        kinds += [.column, .zStack, .button]
      } else {
        kinds = [.square, .text]
      }
      if random.chance(Self.loneSpacerPercent) {
        let spacer = random.element(of: SpacingMember.SpacerKind.allCases)
        return [modified(.spacer(spacer, colour(), inColumn: inColumn))]
      }
      var members = [
        member(of: random.element(of: kinds + Self.playTimeKinds), depth: depth, inColumn: false)
      ]
      for _ in 0..<random.int(in: 0...2) {
        if random.chance(Self.trailingSpacerPercent) {
          let spacer = random.element(of: SpacingMember.SpacerKind.allCases)
          let absentable = SpacingMember.spacer(spacer, colour(), inColumn: inColumn)
          members.append(
            random.chance(Self.conditionalPercent) ? .conditionalSpacer(absentable) : absentable)
        } else {
          let kind = random.element(of: kinds + [.ifWithoutElse, .visibleIf])
          members.append(modified(member(of: kind, depth: depth, inColumn: false)))
        }
      }
      guard inColumn == nil else { return members }
      // A `ZStack`'s row goes on top, where nothing covers the gaps read inside it.
      return members.filter { $0.nestedRows.isEmpty } + members.filter { !$0.nestedRows.isEmpty }
    }
  }
#endif
