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
      var limitationMismatches: [String] = []
      for (number, row) in Self.rows().enumerated() {
        let painted = try SpacingPixels.remoteDocument { row.remote() }
        for difference in try row.differences(in: painted) {
          let message = "row \(number) \(row): \(difference.message)"
          if difference.isKnownLimitation {
            limitationMismatches.append(message)
          } else {
            mismatches.append(message)
          }
        }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
      withKnownIssue("The specification's limitations keep gaps that differ from SwiftUI's") {
        #expect(limitationMismatches.isEmpty)
      }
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
        mismatches += try row.differences(in: painted)
          .map { "row \(number) \(row): \($0.message)" }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
    }

    @Test func theSeededRowsCoverEveryMemberKind() {
      let generated = Set(Self.rows().flatMap { $0.members.flatMap(\.kinds) })

      #expect(generated == Set(SpacingMember.Kind.allCases))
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

    /// Where `painted` differs from SwiftUI, in this row and the rows nested in it. A difference
    /// across a pair the specification's limitations name is marked as known.
    @available(macOS 13.0, *)
    @MainActor func differences(in painted: SpacingPixels) throws
      -> [(isKnownLimitation: Bool, message: String)]
    {
      let units = members.flatMap(\.units)
      let distances = try SpacingPixels.swiftUIDistances { swiftUIMembers() }
      try #require(distances.count == max(units.count - 1, 0), "probe subviews of \(self)")
      let gaps = distances.indices.map { spacing.map { CGFloat($0) } ?? distances[$0] }
      var differences = painted.differences(units: units, gaps: gaps).map { difference in
        let isKnownLimitation = difference.pairs.contains { pair in
          units[pair].limitationAfter || units[pair + 1].limitationBefore
        }
        return (isKnownLimitation: isKnownLimitation, message: difference.message)
      }
      for nested in members.flatMap(\.nestedRows) {
        differences += try nested.differences(in: painted)
      }
      return differences
    }
  }

  extension SpacingMember {
    /// A `ZStack` with an empty container or a framed spacer, where SwiftUI's distance differs.
    var holdsAZStackLimitation: Bool {
      if case .zStack(let members) = self, members.contains(where: \.isZStackLimitation) {
        return true
      }
      return children.contains { $0.holdsAZStackLimitation }
    }

    private var isZStackLimitation: Bool {
      switch self {
      case .emptyRow, .emptyZStack, .spacer(.fixedLength, _, _): true
      case .conditionalSpacer(let spacer): spacer.isZStackLimitation
      default: false
      }
    }

    /// Whether SwiftUI widens this container to the row's leftover. RcCreation needs a flex weight
    /// for that, or the container takes the whole rest of the row and pushes its neighbours off.
    var isAContainerThatFillsItsRow: Bool {
      switch self {
      case .row, .roundedRow, .column, .zStack, .button, .paddedRowEndingInSpacer,
        .filledRowEndingInSpacer:
        holdsAHorizontallyFlexibleView
      default: false
      }
    }

    /// The same along a column's height, for a member of a `VStack`.
    var isAContainerThatFillsItsColumn: Bool {
      switch self {
      case .column, .zStack: holdsAVerticallyFlexibleView
      default: false
      }
    }

    private var holdsAVerticallyFlexibleView: Bool {
      switch self {
      case .spacer(let kind, _, let inColumn): kind != .fixedLength && inColumn != false
      // A scroll view here has a frame.
      case .scrollingRow: false
      default: children.contains { $0.holdsAVerticallyFlexibleView }
      }
    }

    private var holdsAHorizontallyFlexibleView: Bool {
      switch self {
      case .flexible, .paddedRowEndingInSpacer, .filledRowEndingInSpacer: true
      case .spacer(let kind, _, let inColumn): kind != .fixedLength && inColumn != true
      // A scroll view here has a frame.
      case .scrollingRow: false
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
    /// Whether a limitation of the specification makes the gap before, or after, it differ.
    var limitationBefore = false
    var limitationAfter = false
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
      }
    }

    fileprivate var children: [SpacingMember] {
      switch self {
      case .row(let row), .roundedRow(let row, _), .scrollingRow(let row, _): row.members
      case .button(let label): [label]
      case .conditionalSpacer(let spacer): [spacer]
      case .column(let members), .zStack(let members), .customPair(let members),
        .forEach(let members):
        members
      default: []
      }
    }

    var kinds: [Kind] { [kind] + children.flatMap(\.kinds) }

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
      case .row, .column, .zStack, .customPair, .forEach: children.flatMap(\.colours)
      }
    }

    var units: [SpacingUnit] {
      switch self {
      case .customPair, .forEach: children.flatMap(\.units)
      case .ifFalse: []
      case .hidden: [SpacingUnit(unpaintedWidth: CGFloat(Self.side))]
      case .emptyRow, .emptyZStack: [SpacingUnit(unpaintedWidth: 0)]
      case .visibleIf, .ifWithoutElse, .paddedSpacer, .spacerColumn:
        [SpacingUnit(colours: colours, limitationBefore: true, limitationAfter: true)]
      // Only its trailing edge is the spacer's: its leading edge is the square's.
      case .paddedRowEndingInSpacer:
        [SpacingUnit(colours: colours, inset: CGFloat(Self.padding), limitationAfter: true)]
      case .filledRowEndingInSpacer: [SpacingUnit(colours: colours, limitationAfter: true)]
      default:
        [
          SpacingUnit(
            colours: colours, unpaintedWidth: colours.isEmpty ? 0 : nil,
            limitationBefore: holdsAZStackLimitation, limitationAfter: holdsAZStackLimitation)
        ]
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
        return AnyView(ZStack { ForEach(members.indices, id: \.self) { members[$0].swiftUI() } })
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
      }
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

  /// Rows of 1–6 members, containers of containers nested up to 3 deep. Limitation members stand
  /// in the outer row, where the specification names their gaps; a play-time `if` also in stacks.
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
    private static let limitationKinds: [SpacingMember.Kind] = [
      .visibleIf, .ifWithoutElse, .paddedSpacer, .paddedRowEndingInSpacer, .spacerColumn,
      .filledRowEndingInSpacer,
    ]
    /// What a `VStack` or `ZStack` holds; its first member is never a spacer, as a stack of
    /// spacers alone is a limitation row.
    private static let stackedKinds: [SpacingMember.Kind] = [
      .square, .text, .row, .row, .roundedRow, .emptyRow,
    ]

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
      if depth == 1 && !onlyRigid { kinds += Self.limitationKinds + [.scrollingRow, .hidden] }
      let kind = random.element(of: kinds)
      if onlyRigid && kind == .row {
        return .row(
          row(depth: depth + 1, counts: Self.nestedMemberCounts, inAnExplicitRow: true))
      }
      return member(of: kind, depth: depth, inColumn: inColumn)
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
        return .conditionalSpacer(member(of: .spacer, depth: depth, inColumn: inColumn))
      case .paddedSpacer: return .paddedSpacer(colour())
      case .paddedRowEndingInSpacer: return .paddedRowEndingInSpacer(colour(), colour())
      case .spacerColumn: return .spacerColumn(colour())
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
      var members = [member(of: random.element(of: kinds), depth: depth, inColumn: false)]
      // A later member may be absent: a stack of absent members alone is a limitation.
      for _ in 0..<random.int(in: 0...2) {
        if random.chance(Self.trailingSpacerPercent) {
          let spacer = random.element(of: SpacingMember.SpacerKind.allCases)
          let absentable = SpacingMember.spacer(spacer, colour(), inColumn: inColumn)
          members.append(
            random.chance(Self.conditionalPercent) ? .conditionalSpacer(absentable) : absentable)
        } else {
          let kind = random.element(of: kinds + [.ifWithoutElse])
          members.append(member(of: kind, depth: depth, inColumn: false))
        }
      }
      guard inColumn == nil else { return members }
      // A `ZStack`'s row goes on top, where nothing covers the gaps read inside it.
      return members.filter { $0.nestedRows.isEmpty } + members.filter { !$0.nestedRows.isEmpty }
    }
  }
#endif
