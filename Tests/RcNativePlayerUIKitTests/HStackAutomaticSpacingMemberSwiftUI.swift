#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import SwiftUI

  extension SpacingMember {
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

    private func swiftUIText(_ colour: Int) -> some View {
      Text(Self.textContent).foregroundColor(SpacingPalette.color(colour))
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
#endif
