#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// A row's members and its `spacing:`, `nil` for the automatic one.
  struct SpacingRow: CustomStringConvertible {
    let spacing: Double?
    let members: [SpacingMember]

    var description: String {
      "HStack(\(spacing.map { "spacing: \($0)" } ?? "automatic")) \(members)"
    }

    var holdsAScrollView: Bool {
      members.flatMap(\.kinds).contains { $0 == .scrollView || $0 == .scrollingRow }
    }

    @MainActor func remote() -> AnyRemoteView {
      // Weighted content is not a `RemoteView`, so only the row's own builder can hold it.
      let content = RemoteForEach(0..<members.count) { index in
        if case .flexible(let weight, let colour) = members[index] {
          SpacingPalette.remoteBar(colour).flexWeight(Double(weight))
        } else if members[index].isAContainerThatFillsItsRow {
          members[index].remote().flexWeight(1)
        } else {
          members[index].remote()
        }
      }
      guard let spacing else { return AnyRemoteView(RemoteHStack { content }) }
      return AnyRemoteView(RemoteHStack(spacing: spacing) { content })
    }

    @MainActor func swiftUIMembers() -> some View {
      ForEach(members.indices, id: \.self) { members[$0].swiftUI() }
    }

    /// The views SwiftUI lays out as this row's own subviews.
    var views: [SpacingMember] { members.flatMap(\.rowViews) }

    /// How far short of SwiftUI's distance a limitation of the specification paints each pair: all
    /// of a standard gap where RcCreation writes no box.
    @available(macOS 13.0, *)
    @MainActor private func limitationShortfalls(distances: [CGFloat]) throws -> [Int: CGFloat] {
      let standard = CGFloat(8)
      let sides = try views.map { try $0.limitationSides() }
      // A gap before the first painted member, or after the last, cannot be read back.
      let painted = members.flatMap(\.units).map { !$0.colours.isEmpty && $0.unpaintedWidth == nil }
      var shortfalls: [Int: CGFloat] = [:]
      for (pair, distance) in distances.enumerated()
      where painted[...pair].contains(true) && painted[(pair + 1)...].contains(true) {
        let ends = [sides[pair].trailing, sides[pair + 1].leading]
        if ends.contains(.noBox) && distance == standard {
          shortfalls[pair] = standard
        }
      }
      return shortfalls
    }

    /// Where `painted` differs from SwiftUI, in this row and the rows nested in it. A gap is a
    /// known limitation only when it is off by exactly what the limitations of its pairs predict;
    /// a predicted gap that is painted as SwiftUI's is reported too.
    @available(macOS 13.0, *)
    @MainActor func differences(in painted: SpacingPixels, expectingLimitations: Bool = true) throws
      -> [(isKnownLimitation: Bool, message: String)]
    {
      let units = members.flatMap(\.units)
      let distances = try SpacingPixels.swiftUIDistances { swiftUIMembers() }
      try #require(distances.count == max(units.count - 1, 0), "probe subviews of \(self)")
      let gaps = distances.indices.map { spacing.map { CGFloat($0) } ?? distances[$0] }
      var shortfalls =
        expectingLimitations && spacing == nil
        ? try limitationShortfalls(distances: distances) : [:]
      var differences = painted.differences(units: units, gaps: gaps).map { difference in
        let predicted = difference.pairs.reduce(0) { $0 + (shortfalls[$1] ?? 0) }
        let isKnownLimitation =
          predicted != 0
          && difference.shortfall.map { abs($0 - predicted) <= SpacingPixels.tolerance } == true
        if isKnownLimitation {
          for pair in difference.pairs { shortfalls[pair] = nil }
        }
        return (isKnownLimitation: isKnownLimitation, message: difference.message)
      }
      differences += shortfalls.keys.sorted().map { pair in
        (false, "gap \(pair) is not off by \(shortfalls[pair] ?? 0) as predicted, of \(self)")
      }
      for nested in members.flatMap(\.nestedRows) {
        differences += try nested.differences(
          in: painted, expectingLimitations: expectingLimitations)
      }
      return differences
    }
  }

  /// How a limitation of the specification makes the gap on one side of a member differ.
  enum SpacingLimitation {
    /// SwiftUI may space the side and RcCreation writes no gap box.
    case noBox
  }

  extension SpacingMember {
    var rowViews: [SpacingMember] {
      switch self {
      case .customPair, .forEach: children.flatMap(\.rowViews)
      case .ifFalse: []
      default: [self]
      }
    }

    /// The limitation on each side of this member of a row.
    @available(macOS 13.0, *)
    @MainActor func limitationSides() throws
      -> (leading: SpacingLimitation?, trailing: SpacingLimitation?)
    {
      // Rule 6 (a) and (b): SwiftUI's distance on a side is not the same in every play state, `nil`
      // standing for the member being absent.
      var leading: Set<CGFloat?> = []
      var trailing: Set<CGFloat?> = []
      let conditions = self.conditions
      for bits in 0..<(1 << conditions.count) {
        let hidden = Set(conditions.indices.filter { bits >> $0 & 1 == 1 }.map { conditions[$0] })
        let view = resolved(hiding: hidden)
        let distances = try SpacingPixels.swiftUIDistances {
          SpacingPalette.square(0)
          if let view { view.swiftUI() }
          SpacingPalette.square(0)
        }
        leading.insert(distances.count == 2 ? distances[0] : nil)
        trailing.insert(distances.count == 2 ? distances[1] : nil)
      }
      let side = { (distances: Set<CGFloat?>, fixed: SpacingLimitation?) in
        distances.count > 1 ? .noBox : fixed
      }
      return (
        side(leading, staticLimitation(leading: true)),
        side(trailing, staticLimitation(leading: false))
      )
    }

    /// The limitations no condition causes, on the side of the outermost view that has one.
    private func staticLimitation(leading: Bool) -> SpacingLimitation? {
      switch self {
      // A z-stack beside whose view there is a stack whose one view is a spacer or an empty stack.
      case .zStack(let members)
      where members.contains(where: \.isAStackOfOneLookedPastMember)
        && !members.allSatisfy({ $0.isAStackOfOneLookedPastMember || $0.isLookedPastInAZStack }):
        return .noBox
      case .row(let row), .roundedRow(let row, _):
        let views = row.views
        return (leading ? views.first : views.last)?.staticLimitation(leading: leading)
      // A padded or width-framed side is spaced like any view's.
      case .modified(let member, let modifiers, _):
        let spacing: Set<SpacingModifier> = [
          .padding, leading ? .leadingPadding : .trailingPadding, .width, .maxWidth,
        ]
        return spacing.isDisjoint(with: modifiers)
          ? member.staticLimitation(leading: leading) : nil
      case .column, .zStack, .button:
        return children.lazy.compactMap { $0.staticLimitation(leading: leading) }.first
      default: return nil
      }
    }

    private var isAStackOfOneLookedPastMember: Bool {
      switch self {
      case .row(let row): row.members.count == 1 && row.members[0].isLookedPastInAZStack
      case .zStack(let members): members.count == 1 && members[0].isLookedPastInAZStack
      default: false
      }
    }

    private var isLookedPastInAZStack: Bool {
      switch self {
      case .spacer, .emptyRow, .emptyZStack: true
      default: false
      }
    }

    /// The colours of the views a condition shows while playing.
    private var conditions: [Int] {
      switch self {
      case .visibleIf(let colour), .ifWithoutElse(let colour), .titleColumn(_, let colour): [colour]
      case .conditionalSpacer(let spacer): spacer.colours
      default: children.flatMap(\.conditions)
      }
    }

    /// What SwiftUI sees while the conditions of `hidden` are false; `nil` for no view.
    private func resolved(hiding hidden: Set<Int>) -> SpacingMember? {
      let shown = { (members: [SpacingMember]) in
        members.compactMap { $0.resolved(hiding: hidden) }
      }
      let row = { (row: SpacingRow) in
        SpacingRow(spacing: row.spacing, members: shown(row.members))
      }
      switch self {
      case .visibleIf(let colour), .ifWithoutElse(let colour):
        return hidden.contains(colour) ? nil : self
      case .conditionalSpacer(let spacer):
        return hidden.isDisjoint(with: spacer.colours) ? self : nil
      case .titleColumn(let title, let subtitle):
        return hidden.contains(subtitle) ? .column([.text(.body, title)]) : self
      case .row(let content): return .row(row(content))
      case .roundedRow(let content, let colour): return .roundedRow(row(content), colour)
      case .scrollingRow(let content, let colour): return .scrollingRow(row(content), colour)
      case .button(let label): return label.resolved(hiding: hidden).map { .button($0) }
      case .column(let members): return .column(shown(members))
      case .zStack(let members): return .zStack(shown(members))
      case .modified(let member, let modifiers, let colour):
        return member.resolved(hiding: hidden).map { .modified($0, modifiers, colour) }
      case .customPair(let members), .forEach(let members): return .forEach(shown(members))
      default: return self
      }
    }

    private var isAFlexibleSpacer: Bool {
      if case .spacer(let kind, _, _) = self { kind != .fixedLength } else { false }
    }

    /// Whether SwiftUI widens this container to the row's leftover. RcCreation needs a flex weight
    /// for that, or the container takes the whole rest of the row and pushes its neighbours off.
    var isAContainerThatFillsItsRow: Bool {
      switch self {
      case .row, .roundedRow, .column, .zStack, .button, .paddedRowEndingInSpacer,
        .filledRowEndingInSpacer:
        holdsAHorizontallyFlexibleView
      // A flexible spacer writes its own weight.
      case .modified(let member, _, _): !member.isAFlexibleSpacer && holdsAHorizontallyFlexibleView
      default: false
      }
    }

    /// The same along a column's height, for a member of a `VStack`.
    var isAContainerThatFillsItsColumn: Bool {
      switch self {
      case .column, .zStack: holdsAVerticallyFlexibleView
      case .modified(let member, _, _): !member.isAFlexibleSpacer && holdsAVerticallyFlexibleView
      default: false
      }
    }

    private var holdsAVerticallyFlexibleView: Bool {
      switch self {
      case .spacer(let kind, _, let inColumn): kind != .fixedLength && inColumn != false
      // A scroll view here has a frame.
      case .scrollingRow: false
      case .modified(let member, let modifiers, _):
        !modifiers.contains(.height) && member.holdsAVerticallyFlexibleView
      default: children.contains { $0.holdsAVerticallyFlexibleView }
      }
    }

    private var holdsAHorizontallyFlexibleView: Bool {
      switch self {
      case .flexible, .paddedRowEndingInSpacer, .filledRowEndingInSpacer: true
      case .spacer(let kind, _, let inColumn): kind != .fixedLength && inColumn != true
      // A scroll view here has a frame.
      case .scrollingRow: false
      // The outermost frame that sets a width decides.
      case .modified(let member, let modifiers, _):
        switch modifiers.last(where: { $0 == .width || $0 == .maxWidth }) {
        case .width: false
        case .maxWidth: true
        default: member.holdsAHorizontallyFlexibleView
        }
      default: children.contains { $0.holdsAHorizontallyFlexibleView }
      }
    }
  }

  extension [SpacingUnit] {
    var isUnpainted: Bool { allSatisfy(\.colours.isEmpty) }
  }

  /// One subview of a row, as SwiftUI's layout sees it.
  struct SpacingUnit {
    /// The palette colours painted inside it.
    var colours: [Int] = []
    /// The unpainted padding on each of its sides.
    var inset: CGFloat = 0
    /// Its width when it paints nothing, which the gap around it then includes.
    var unpaintedWidth: CGFloat?
  }
#endif
