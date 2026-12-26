#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI

  extension SpacingMember {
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
          RemoteButton(action: .host(id: 1)) { label.remote() }.buttonStyle(.plain))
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

    /// Text in its background's colour, so its box is solid and no glyph is read as another member.
    @MainActor private func solidText(_ colour: Int) -> some RemoteView {
      RemoteText(Self.textContent).foregroundStyle(.hex(SpacingPalette.rgb(colour)))
    }
  }

  private struct RemotePair: RemoteView {
    let first: AnyRemoteView
    let second: AnyRemoteView

    var body: some RemoteView {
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
#endif
