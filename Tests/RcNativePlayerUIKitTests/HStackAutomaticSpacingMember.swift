#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI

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

    var children: [SpacingMember] {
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
    var framedLength: Float {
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

    var colours: [Int] {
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
#endif
