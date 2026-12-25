#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation
  import SwiftUI
  import Testing

  /// Generated rows, each built as SwiftUI and as RcCreation: the painted gaps of the RcCreation
  /// row are SwiftUI's own distances.
  @MainActor @Suite struct HStackAutomaticSpacingSpaceTests {
    /// The seed the specification names ("SPACING1" in ASCII).
    private static let seed: UInt64 = 0x5350_4143_494E_4731
    private static let rowCount = 300
    private static let reportedMismatches = 25

    @available(macOS 13.0, *)
    @Test func aGeneratedRowPaintsSwiftUIsGaps() throws {
      var mismatches: [String] = []
      for (number, row) in Self.rows().enumerated() {
        let painted = try SpacingPixels.remoteDocument { row.remote() }
        for difference in try row.differences(in: painted) {
          let message = "row \(number) \(row): \(difference.message)"
          guard difference.isKnownLimitation else {
            mismatches.append(message)
            continue
          }
          withKnownIssue("A limitation of the specification keeps a gap off, or adds one") {
            Issue.record("\(message)")
          }
        }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
    }

    /// The harness's control: SwiftUI's own `HStack`, read by the same pixel reader, has the
    /// distances the comparison expects, so the description, probe and reader agree.
    @available(macOS 13.0, *)
    @Test func theSameComparisonPassesOnSwiftUIsOwnPaint() throws {
      var mismatches: [String] = []
      // `ImageRenderer` cannot draw a scroll view.
      for (number, row) in Self.rows().enumerated() where !row.holdsAScrollView {
        let painted = try SpacingPixels.swiftUI {
          HStack(spacing: row.spacing.map { CGFloat($0) }) { row.swiftUIMembers() }
        }
        mismatches += try row.differences(in: painted, expectingLimitations: false)
          .map { "row \(number) \(row): \($0.message)" }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
    }

    @Test func theSeededRowsCoverEveryMemberKind() {
      let generated = Set(Self.rows().flatMap { $0.members.flatMap(\.kinds) })

      #expect(generated == Set(SpacingMember.Kind.allCases))
    }

    @Test func theSeededRowsCoverEveryModifierAloneAndAsTheOuterOfTwo() {
      let chains = Self.rows().flatMap { $0.members.flatMap(\.modifierChains) }

      let alone = Set(chains.filter { $0.count == 1 }.compactMap(\.last))
      let outerOfTwo = Set(chains.filter { $0.count == 2 }.compactMap(\.last))

      #expect(alone == Set(SpacingModifier.allCases))
      #expect(outerOfTwo == Set(SpacingModifier.allCases))
    }

    private static func rows() -> [SpacingRow] {
      var generator = SpacingRowGenerator(random: SplitMix64(seed: seed))
      return (0..<rowCount).map { _ in generator.row() }
    }
  }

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
    /// of a standard gap where RcCreation writes no box, or one gap over where it adds one.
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
        } else if distance == 0, sides[pair].trailing == .extraBox,
          try views[pair + 1].isSpacedFromASquare(leading: true)
        {
          shortfalls[pair] = -standard
        } else if distance == 0, sides[pair + 1].leading == .extraBox,
          try views[pair].isSpacedFromASquare(leading: false)
        {
          shortfalls[pair] = -standard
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
    /// RcCreation writes a gap box SwiftUI does not have.
    case extraBox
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
      // The extra box is written whatever a condition does.
      let side = { (distances: Set<CGFloat?>, fixed: SpacingLimitation?) in
        distances.count > 1 && fixed != .extraBox ? .noBox : fixed
      }
      return (
        side(leading, staticLimitation(leading: true)),
        side(trailing, staticLimitation(leading: false))
      )
    }

    /// Whether SwiftUI puts a gap on that side of this member beside a square.
    @available(macOS 13.0, *)
    @MainActor func isSpacedFromASquare(leading: Bool) throws -> Bool {
      let distances = try SpacingPixels.swiftUIDistances {
        SpacingPalette.square(0)
        swiftUI()
        SpacingPalette.square(0)
      }
      return (leading ? distances.first : distances.last) ?? 0 > 0
    }

    /// The limitations no condition causes, on the side of the outermost view that has one.
    private func staticLimitation(leading: Bool) -> SpacingLimitation? {
      switch self {
      // The one z-stack case: only spacers and empty stacks, one of them a `VStack { Spacer() }`.
      case .zStack(let members)
      where members.contains(where: \.isAColumnOfOneSpacer)
        && members.allSatisfy({ $0.isAColumnOfOneSpacer || $0.isLookedPastInAZStack }):
        return .extraBox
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

    private var isAColumnOfOneSpacer: Bool {
      switch self {
      case .spacerColumn: true
      case .column(let members):
        members.count == 1 && members[0].kind == .spacer
      default: false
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

  /// A described view; every painted leaf has its own palette colour.
  indirect enum SpacingMember: CustomStringConvertible {
    enum TextStyle: CaseIterable { case body, headline, largeTitle, caption, footnote }
    enum SpacerKind: CaseIterable { case flexible, zeroMinimum, fixedLength }

    /// What a seed may choose; every case is one row of the specification's input matrix.
    enum Kind: CaseIterable {
      case square, canvas, image, text, paddedText, roundedText, hidden, spacer, flexible
      case row, column, zStack, customPair, forEach, emptyRow, emptyZStack, ifFalse, ifElse
      case visibleIf, ifWithoutElse, conditionalSpacer, paddedSpacer, paddedRowEndingInSpacer,
        spacerColumn
      case roundedRow, button, titleColumn, scrollView, scrollingRow, filledRowEndingInSpacer
      case modified
    }

    case square(Int)
    case canvas(Int)
    case image(Int)
    case text(TextStyle, Int)
    case paddedText(Int)
    case roundedText(Int)
    case hidden(Int)
    case spacer(SpacerKind, Int, inColumn: Bool?)
    case flexible(weight: Int, Int)
    case row(SpacingRow)
    case column([SpacingMember])
    case zStack([SpacingMember])
    case customPair([SpacingMember])
    case forEach([SpacingMember])
    case emptyRow
    case emptyZStack
    case ifFalse(Int)
    case ifElse(Int, Int)
    case visibleIf(Int)
    case ifWithoutElse(Int)
    /// A spacer under a play-time `if` with no `else`.
    case conditionalSpacer(SpacingMember)
    case paddedSpacer(Int)
    case paddedRowEndingInSpacer(Int, Int)
    case spacerColumn(Int)
    case roundedRow(SpacingRow, Int)
    /// A button with a plain style, its label a text or a row.
    case button(SpacingMember)
    /// A title over a subtitle shown by a play-time condition.
    case titleColumn(Int, Int)
    /// A view under paddings and frames, innermost first, on a background that shows their area.
    case modified(SpacingMember, [SpacingModifier], Int)
    case scrollView(horizontal: Bool, holdsSpacer: Bool, Int)
    case scrollingRow(SpacingRow, Int)
    case filledRowEndingInSpacer(Int, Int)

    static let side: Float = 20
    static let fixedSpacerLength = 10.0
    static let padding: Float = 4
    static let cornerRadius = 4.0
    static let textContent = "Text"
    /// Wider than the three small members a scrolling row holds, so none is clipped.
    static let scrollWidth: Float = 160
    static let scrollHeight: Float = 40
    static let framedLeafLength: Float = 40
    static let framedContainerLength: Float = 300

    var description: String {
      switch self {
      case .square: "square"
      case .canvas: "canvas"
      case .image: "image"
      case .text(let style, _): "text(\(style))"
      case .paddedText: "paddedText"
      case .roundedText: "roundedText"
      case .hidden: "hidden"
      case .spacer(let kind, _, _): "Spacer(\(kind))"
      case .flexible(let weight, _): "flexible(\(weight))"
      case .row(let row): row.description
      case .column(let members): "VStack\(members)"
      case .zStack(let members): "ZStack\(members)"
      case .customPair(let members): "customPair\(members)"
      case .forEach(let members): "ForEach\(members)"
      case .emptyRow: "HStack{}"
      case .emptyZStack: "ZStack{}"
      case .ifFalse: "if false"
      case .ifElse: "RemoteIf-else"
      case .visibleIf: "visible(if:)"
      case .ifWithoutElse: "RemoteIf"
      case .conditionalSpacer(let spacer): "RemoteIf{\(spacer)}"
      case .paddedSpacer: "Spacer().padding"
      case .paddedRowEndingInSpacer: "HStack{sq; Spacer}.padding"
      case .spacerColumn: "VStack{Spacer}"
      case .roundedRow(let row, _): "\(row).roundedBackground"
      case .button(let label): "Button{\(label)}"
      case .titleColumn: "VStack{title; subtitle.visible}"
      case .scrollView(let horizontal, let holdsSpacer, _):
        "ScrollView(horizontal: \(horizontal), spacer: \(holdsSpacer))"
      case .scrollingRow(let row, _): "ScrollView{\(row)}"
      case .filledRowEndingInSpacer: "HStack{text; Spacer}.maxWidth"
      case .modified(let member, let modifiers, _): "\(member)\(modifiers)"
      }
    }

    var kind: Kind {
      switch self {
      case .square: .square
      case .canvas: .canvas
      case .image: .image
      case .text: .text
      case .paddedText: .paddedText
      case .roundedText: .roundedText
      case .hidden: .hidden
      case .spacer: .spacer
      case .flexible: .flexible
      case .row: .row
      case .column: .column
      case .zStack: .zStack
      case .customPair: .customPair
      case .forEach: .forEach
      case .emptyRow: .emptyRow
      case .emptyZStack: .emptyZStack
      case .ifFalse: .ifFalse
      case .ifElse: .ifElse
      case .visibleIf: .visibleIf
      case .ifWithoutElse: .ifWithoutElse
      case .conditionalSpacer: .conditionalSpacer
      case .paddedSpacer: .paddedSpacer
      case .paddedRowEndingInSpacer: .paddedRowEndingInSpacer
      case .spacerColumn: .spacerColumn
      case .roundedRow: .roundedRow
      case .button: .button
      case .titleColumn: .titleColumn
      case .scrollView: .scrollView
      case .scrollingRow: .scrollingRow
      case .filledRowEndingInSpacer: .filledRowEndingInSpacer
      case .modified: .modified
      }
    }

    fileprivate var children: [SpacingMember] {
      switch self {
      case .row(let row), .roundedRow(let row, _), .scrollingRow(let row, _): row.members
      case .button(let label): [label]
      case .conditionalSpacer(let spacer): [spacer]
      case .modified(let member, _, _): [member]
      case .column(let members), .zStack(let members), .customPair(let members),
        .forEach(let members):
        members
      default: []
      }
    }

    var kinds: [Kind] { [kind] + children.flatMap(\.kinds) }

    /// A frame's length: a container's is wider and taller than its few small views.
    fileprivate var framedLength: Float {
      children.isEmpty ? Self.framedLeafLength : Self.framedContainerLength
    }

    var modifierChains: [[SpacingModifier]] {
      let own: [[SpacingModifier]] =
        if case .modified(_, let modifiers, _) = self { [modifiers] } else { [] }
      return own + children.flatMap(\.modifierChains)
    }

    /// The rows whose own gaps are checked, not counting rows inside those.
    var nestedRows: [SpacingRow] {
      switch self {
      case .row(let row), .roundedRow(let row, _), .scrollingRow(let row, _): return [row]
      // Only the top layer of a `ZStack` is sure to be uncovered.
      case .zStack(let members): return members.last?.nestedRows ?? []
      default: return children.flatMap(\.nestedRows)
      }
    }

    private var colours: [Int] {
      switch self {
      case .square(let colour), .canvas(let colour), .image(let colour), .text(_, let colour),
        .paddedText(let colour), .roundedText(let colour), .spacer(_, let colour, _),
        .flexible(_, let colour), .visibleIf(let colour), .ifWithoutElse(let colour),
        .paddedSpacer(let colour), .spacerColumn(let colour):
        [colour]
      case .ifElse(let shown, _): [shown]
      case .titleColumn(let title, let subtitle): [title, subtitle]
      case .scrollView(_, _, let colour): [colour]
      case .roundedRow(_, let colour), .scrollingRow(_, let colour):
        [colour] + children.flatMap(\.colours)
      case .filledRowEndingInSpacer(let text, let spacer): [text, spacer]
      case .button, .conditionalSpacer: children.flatMap(\.colours)
      case .paddedRowEndingInSpacer(let square, let spacer): [square, spacer]
      case .hidden, .emptyRow, .emptyZStack, .ifFalse: []
      case .modified(let member, _, let colour): [colour] + member.colours
      case .row, .column, .zStack, .customPair, .forEach: children.flatMap(\.colours)
      }
    }

    var units: [SpacingUnit] {
      switch self {
      case .customPair, .forEach: children.flatMap(\.units)
      case .ifFalse: []
      case .hidden: [SpacingUnit(unpaintedWidth: CGFloat(Self.side))]
      case .emptyRow, .emptyZStack: [SpacingUnit(unpaintedWidth: 0)]
      case .paddedRowEndingInSpacer:
        [SpacingUnit(colours: colours, inset: CGFloat(Self.padding))]
      default: [SpacingUnit(colours: colours, unpaintedWidth: colours.isEmpty ? 0 : nil)]
      }
    }

    @MainActor func remote() -> AnyRemoteView {
      let side = RemoteFloat(Self.side)
      let padding = RemoteFloat(Self.padding)
      switch self {
      case .square(let colour):
        return AnyRemoteView(SpacingPalette.remoteSquare(colour))
      case .canvas(let colour):
        return AnyRemoteView(
          RemoteCanvas { context, _ in
            context.fill(
              .rect(RemoteRect(x: 0, y: 0, width: side, height: side)),
              with: .hex(SpacingPalette.rgb(colour)))
          }
          .frame(width: side, height: side))
      case .image(let colour):
        let pixels = Int(Self.side)
        return AnyRemoteView(
          RemoteImage(png: SpacingPalette.png(colour), pixelWidth: pixels, pixelHeight: pixels)
            .frame(width: side, height: side))
      case .text(let style, let colour):
        return AnyRemoteView(
          solidText(colour).font(style.remote).background(.hex(SpacingPalette.rgb(colour))))
      case .paddedText(let colour):
        return AnyRemoteView(
          solidText(colour).padding(padding).background(.hex(SpacingPalette.rgb(colour))))
      case .roundedText(let colour):
        return AnyRemoteView(
          solidText(colour).background(
            .hex(SpacingPalette.rgb(colour)),
            in: .roundedRectangle(cornerRadius: Self.cornerRadius)))
      case .hidden(let colour):
        return AnyRemoteView(SpacingPalette.remoteSquare(colour).hidden())
      case .spacer(let kind, let colour, let inColumn):
        let spacer =
          switch kind {
          case .flexible: RemoteSpacer()
          case .zeroMinimum: RemoteSpacer(minLength: 0)
          case .fixedLength: RemoteSpacer(length: RemoteFloat(Float(Self.fixedSpacerLength)))
          }
        // A spacer is flat across its stack, so it takes a length there to be seen.
        let background = SpacingPalette.rgb(colour)
        guard let inColumn else { return AnyRemoteView(spacer.background(.hex(background))) }
        return inColumn
          ? AnyRemoteView(spacer.frame(width: side).background(.hex(background)))
          : AnyRemoteView(spacer.frame(height: side).background(.hex(background)))
      case .flexible:
        preconditionFailure("A flexible member is written by its row")
      case .row(let row):
        return row.remote()
      case .column(let members):
        let content = RemoteForEach(0..<members.count) { index in
          if members[index].isAContainerThatFillsItsColumn {
            members[index].remote().flexWeight(1)
          } else {
            members[index].remote()
          }
        }
        return AnyRemoteView(RemoteVStack { content })
      case .zStack(let members):
        return AnyRemoteView(
          RemoteZStack { RemoteForEach(0..<members.count) { members[$0].remote() } })
      case .customPair(let members):
        return AnyRemoteView(RemotePair(first: members[0].remote(), second: members[1].remote()))
      case .forEach(let members):
        return AnyRemoteView(RemoteForEach(0..<members.count) { members[$0].remote() })
      case .emptyRow:
        return AnyRemoteView(RemoteHStack {})
      case .emptyZStack:
        return AnyRemoteView(RemoteZStack {})
      case .ifFalse(let colour):
        return AnyRemoteView(RemoteOptional(isPresent: false, colour: colour))
      case .ifElse(let shown, let other):
        let flag = RemoteVariable("either\(shown)", default: true)
        return AnyRemoteView(
          RemoteIf(RemoteBool(flag)) {
            SpacingPalette.remoteSquare(shown)
          } else: {
            SpacingPalette.remoteSquare(other)
          })
      case .visibleIf(let colour):
        let flag = RemoteVariable("visible\(colour)", default: true)
        return AnyRemoteView(SpacingPalette.remoteSquare(colour).visible(if: RemoteBool(flag)))
      case .ifWithoutElse(let colour):
        let flag = RemoteVariable("only\(colour)", default: true)
        return AnyRemoteView(RemoteIf(RemoteBool(flag)) { SpacingPalette.remoteSquare(colour) })
      case .conditionalSpacer(let spacer):
        let flag = RemoteVariable("spacer\(spacer.colours)", default: true)
        return AnyRemoteView(RemoteIf(RemoteBool(flag)) { spacer.remote() })
      case .paddedSpacer(let colour):
        return AnyRemoteView(
          RemoteSpacer().padding(.horizontal, padding).frame(height: side)
            .background(.hex(SpacingPalette.rgb(colour))))
      case .paddedRowEndingInSpacer(let square, let spacer):
        return AnyRemoteView(
          RemoteHStack {
            SpacingPalette.remoteSquare(square)
            RemoteSpacer().frame(height: side).background(.hex(SpacingPalette.rgb(spacer)))
          }
          .padding(padding))
      case .spacerColumn(let colour):
        return AnyRemoteView(
          RemoteVStack {
            RemoteSpacer().frame(width: side).background(.hex(SpacingPalette.rgb(colour)))
          })
      case .roundedRow(let row, let colour):
        return AnyRemoteView(
          row.remote().background(
            .hex(SpacingPalette.rgb(colour)),
            in: .roundedRectangle(cornerRadius: Self.cornerRadius)))
      case .button(let label):
        return AnyRemoteView(
          RemoteButton(action: .host(id: 1)) { label.remote() }.buttonStyle(RemoteLabelOnly()))
      case .titleColumn(let title, let subtitle):
        let flag = RemoteVariable("subtitle\(subtitle)", default: true)
        return AnyRemoteView(
          RemoteVStack {
            Self.text(.body, title).remote()
            Self.text(.caption, subtitle).remote().visible(if: RemoteBool(flag))
          })
      case .scrollView(let horizontal, let holdsSpacer, let colour):
        return AnyRemoteView(
          RemoteScrollView(horizontal ? .horizontal : .vertical) {
            if holdsSpacer { RemoteSpacer() }
          }
          .frame(width: side, height: side).background(.hex(SpacingPalette.rgb(colour))))
      case .scrollingRow(let row, let colour):
        return AnyRemoteView(
          RemoteScrollView(.horizontal) { row.remote() }
            .frame(
              width: RemoteFloat(Self.scrollWidth), height: RemoteFloat(Self.scrollHeight)
            )
            .background(.hex(SpacingPalette.rgb(colour))))
      case .filledRowEndingInSpacer(let text, let spacer):
        return AnyRemoteView(
          RemoteHStack {
            Self.text(.body, text).remote()
            RemoteSpacer().frame(height: side).background(.hex(SpacingPalette.rgb(spacer)))
          }
          .frame(maxWidth: .infinity))
      case .modified(let member, let modifiers, let colour):
        let view = modifiers.reduce(member.remote()) { $1.remote($0, length: member.framedLength) }
        return AnyRemoteView(view.background(.hex(SpacingPalette.rgb(colour))))
      }
    }

    @MainActor func swiftUI() -> AnyView {
      let side = CGFloat(Self.side)
      let padding = CGFloat(Self.padding)
      switch self {
      case .square(let colour), .visibleIf(let colour), .ifWithoutElse(let colour),
        .ifElse(let colour, _):
        return AnyView(SpacingPalette.square(colour))
      case .canvas(let colour):
        return AnyView(
          Canvas { context, size in
            context.fill(
              Path(CGRect(origin: .zero, size: size)), with: .color(SpacingPalette.color(colour)))
          }
          .frame(width: side, height: side))
      case .image(let colour):
        return AnyView(Image(decorative: SpacingPalette.image(colour), scale: 1))
      case .text(let style, let colour):
        return AnyView(
          swiftUIText(colour).font(style.swiftUI).background(SpacingPalette.color(colour)))
      case .paddedText(let colour):
        return AnyView(
          swiftUIText(colour).padding(padding).background(SpacingPalette.color(colour)))
      case .roundedText(let colour):
        return AnyView(
          swiftUIText(colour).background(
            SpacingPalette.color(colour), in: RoundedRectangle(cornerRadius: Self.cornerRadius)))
      case .hidden(let colour):
        return AnyView(SpacingPalette.square(colour).hidden())
      case .spacer(let kind, let colour, let inColumn):
        let spacer = Spacer(minLength: kind == .zeroMinimum ? 0 : nil)
        let length = kind == .fixedLength ? CGFloat(Self.fixedSpacerLength) : nil
        let background = SpacingPalette.color(colour)
        guard let inColumn else {
          // A `frame(width: nil)` RcCreation's side lacks would change SwiftUI's z-stack spacing.
          if length == nil { return AnyView(spacer.background(background)) }
          return AnyView(spacer.frame(width: length).background(background))
        }
        return inColumn
          ? AnyView(spacer.frame(width: side, height: length).background(background))
          : AnyView(spacer.frame(width: length, height: side).background(background))
      case .flexible(_, let colour):
        return AnyView(SpacingPalette.color(colour).frame(maxWidth: .infinity).frame(height: side))
      case .row(let row):
        return AnyView(
          HStack(spacing: row.spacing.map { CGFloat($0) }) { row.swiftUIMembers() })
      case .column(let members):
        return AnyView(VStack { ForEach(members.indices, id: \.self) { members[$0].swiftUI() } })
      case .zStack(let members):
        return Self.zStack(members)
      case .customPair(let members):
        return AnyView(SwiftUIPair(first: members[0].swiftUI(), second: members[1].swiftUI()))
      case .forEach(let members):
        return AnyView(ForEach(members.indices, id: \.self) { members[$0].swiftUI() })
      case .emptyRow:
        return AnyView(HStack {})
      case .emptyZStack:
        return AnyView(ZStack {})
      case .conditionalSpacer(let spacer):
        return spacer.swiftUI()
      case .ifFalse:
        return AnyView(EmptyView())
      case .paddedSpacer(let colour):
        return AnyView(
          Spacer().padding(.horizontal, padding).frame(height: side)
            .background(SpacingPalette.color(colour)))
      case .paddedRowEndingInSpacer(let square, let spacer):
        return AnyView(
          HStack {
            SpacingPalette.square(square)
            Spacer().frame(height: side).background(SpacingPalette.color(spacer))
          }
          .padding(padding))
      case .spacerColumn(let colour):
        return AnyView(
          VStack { Spacer().frame(width: side).background(SpacingPalette.color(colour)) })
      case .roundedRow(let row, let colour):
        return AnyView(
          HStack(spacing: row.spacing.map { CGFloat($0) }) { row.swiftUIMembers() }
            .background(
              SpacingPalette.color(colour), in: RoundedRectangle(cornerRadius: Self.cornerRadius)))
      case .button(let label):
        return AnyView(Button(action: {}, label: { label.swiftUI() }).buttonStyle(.plain))
      case .titleColumn(let title, let subtitle):
        return AnyView(
          VStack {
            Self.text(.body, title).swiftUI()
            Self.text(.caption, subtitle).swiftUI()
          })
      case .scrollView(let horizontal, let holdsSpacer, let colour):
        return AnyView(
          ScrollView(horizontal ? .horizontal : .vertical) {
            if holdsSpacer { Spacer() }
          }
          .frame(width: side, height: side).background(SpacingPalette.color(colour)))
      case .scrollingRow(let row, let colour):
        return AnyView(
          ScrollView(.horizontal) {
            HStack(spacing: row.spacing.map { CGFloat($0) }) { row.swiftUIMembers() }
          }
          .frame(width: CGFloat(Self.scrollWidth), height: CGFloat(Self.scrollHeight))
          .background(SpacingPalette.color(colour)))
      case .filledRowEndingInSpacer(let text, let spacer):
        return AnyView(
          HStack {
            Self.text(.body, text).swiftUI()
            Spacer().frame(height: side).background(SpacingPalette.color(spacer))
          }
          .frame(maxWidth: .infinity))
      case .modified(let member, let modifiers, let colour):
        let view = modifiers.reduce(member.swiftUI()) {
          $1.swiftUI($0, length: member.framedLength)
        }
        return AnyView(view.background(SpacingPalette.color(colour)))
      }
    }

    /// SwiftUI spaces a stack of one spacer by its type, which `AnyView` and `ForEach` hide.
    @MainActor private static func zStack(_ members: [SpacingMember]) -> AnyView {
      guard members.count == 1, case .spacer(let kind, let colour, nil) = members[0],
        kind != .fixedLength
      else {
        return AnyView(ZStack { ForEach(members.indices, id: \.self) { members[$0].swiftUI() } })
      }
      return AnyView(
        ZStack {
          Spacer(minLength: kind == .zeroMinimum ? 0 : nil)
            .background(SpacingPalette.color(colour))
        })
    }

    /// Text in its background's colour, so its box is solid and no glyph is read as another member.
    @MainActor private func solidText(_ colour: Int) -> some RemoteView {
      RemoteText(Self.textContent).foregroundStyle(.hex(SpacingPalette.rgb(colour)))
    }

    private func swiftUIText(_ colour: Int) -> some View {
      Text(Self.textContent).foregroundColor(SpacingPalette.color(colour))
    }
  }

  extension SpacingMember.TextStyle {
    var remote: RemoteFont {
      switch self {
      case .body: .body
      case .headline: .headline
      case .largeTitle: .largeTitle
      case .caption: .caption
      case .footnote: .footnote
      }
    }

    var swiftUI: Font {
      switch self {
      case .body: .body
      case .headline: .headline
      case .largeTitle: .largeTitle
      case .caption: .caption
      case .footnote: .footnote
      }
    }
  }

  /// A padding or a frame, written the same on both sides.
  enum SpacingModifier: CaseIterable {
    case padding, leadingPadding, trailingPadding, zeroPadding, width, height, maxWidth

    @MainActor func remote(_ view: AnyRemoteView, length: Float) -> AnyRemoteView {
      let inset = RemoteFloat(SpacingMember.padding)
      let length = RemoteFloat(length)
      return switch self {
      case .padding: AnyRemoteView(view.padding(inset))
      case .leadingPadding: AnyRemoteView(view.padding(.leading, inset))
      case .trailingPadding: AnyRemoteView(view.padding(.trailing, inset))
      case .zeroPadding: AnyRemoteView(view.padding(0))
      case .width: AnyRemoteView(view.frame(width: length))
      case .height: AnyRemoteView(view.frame(height: length))
      case .maxWidth: AnyRemoteView(view.frame(maxWidth: .infinity))
      }
    }

    @MainActor func swiftUI(_ view: AnyView, length: Float) -> AnyView {
      let inset = CGFloat(SpacingMember.padding)
      let length = CGFloat(length)
      return switch self {
      case .padding: AnyView(view.padding(inset))
      case .leadingPadding: AnyView(view.padding(.leading, inset))
      case .trailingPadding: AnyView(view.padding(.trailing, inset))
      case .zeroPadding: AnyView(view.padding(0))
      case .width: AnyView(view.frame(width: length))
      case .height: AnyView(view.frame(height: length))
      case .maxWidth: AnyView(view.frame(maxWidth: .infinity))
      }
    }
  }

  /// A button's label alone, as SwiftUI's plain style draws it.
  struct RemoteLabelOnly: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView { configuration.label }
  }

  private struct RemotePair: RemoteView {
    let first: AnyRemoteView
    let second: AnyRemoteView

    var body: some RemoteView {
      first
      second
    }
  }

  private struct SwiftUIPair: View {
    let first: AnyView
    let second: AnyView

    var body: some View {
      first
      second
    }
  }

  /// A creation-time `if` with no `else`.
  private struct RemoteOptional: RemoteView {
    let isPresent: Bool
    let colour: Int

    var body: some RemoteView {
      if isPresent { SpacingPalette.remoteSquare(colour) }
    }
  }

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
