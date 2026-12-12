#if canImport(SwiftUI)
  import RcCreation
  import SwiftUI
  import Testing

  /// The colours a parity fixture paints with: pure enough that each one's pixels are found by
  /// colour alone in every renderer's capture.
  enum ParityColor: String, CaseIterable, Sendable {
    case red, green, blue, yellow

    var components: (red: Double, green: Double, blue: Double) {
      switch self {
      case .red: (1, 0, 0)
      case .green: (0, 1, 0)
      case .blue: (0, 0, 1)
      case .yellow: (1, 1, 0)
      }
    }

    var swiftUI: Color {
      Color(.sRGB, red: components.red, green: components.green, blue: components.blue)
    }

    var remote: RemoteColor {
      RemoteColor(
        RemoteColorValue(red: components.red, green: components.green, blue: components.blue))
    }
  }

  /// One layout written twice, as a SwiftUI view and as the same code with RcCreation's names, at
  /// a size in points. Both are centred in that size by a z-stack, as a SwiftUI host centres its
  /// root view.
  struct ParityFixture: Sendable, CustomTestStringConvertible {
    let name: String
    let width: CGFloat
    let height: CGFloat
    let swiftUI: @MainActor @Sendable () -> AnyView
    let remote: @Sendable () -> RemoteDocument

    var testDescription: String { name }

    /// Captures and documents are written at this many pixels per point.
    static let displayScale: CGFloat = 2

    init<Reference: View, Authored: RemoteView>(
      _ name: String, width: CGFloat, height: CGFloat,
      @ViewBuilder swiftUI: @escaping @MainActor @Sendable () -> Reference,
      @RemoteViewBuilder remote: @escaping @Sendable () -> Authored
    ) {
      self.name = name
      self.width = width
      self.height = height
      self.swiftUI = { AnyView(ZStack { swiftUI() }) }
      self.remote = {
        RemoteDocument(width: width, height: height, displayScale: Self.displayScale) {
          RemoteZStack { remote() }.frame(width: RemoteFloat(width), height: RemoteFloat(height))
        }
      }
    }
  }

  /// A view whose body is two views: SwiftUI lays them out as two stack members.
  private struct TwoSquares: View {
    let side: CGFloat
    var body: some View {
      ParityColor.red.swiftUI.frame(width: side, height: side)
      ParityColor.green.swiftUI.frame(width: side, height: side)
    }
  }

  private struct RemoteTwoSquares: RemoteView {
    let side: RemoteFloat
    var body: some RemoteView {
      ParityColor.red.remote.frame(width: side, height: side)
      ParityColor.green.remote.frame(width: side, height: side)
    }
  }

  /// A view whose body is a spacer: still a spacer to the stack it sits in.
  private struct Gap: View {
    var body: some View { Spacer() }
  }

  private struct RemoteGap: RemoteView {
    var body: some RemoteView { RemoteSpacer() }
  }

  extension ParityFixture {
    private static let red = ParityColor.red
    private static let green = ParityColor.green
    private static let blue = ParityColor.blue

    private static func alignedSwitch(variable: Bool) -> ParityFixture {
      let selection: RemoteBool =
        variable ? RemoteBool(RemoteVariable("Selected", default: true)) : true
      return ParityFixture(
        variable ? "zstack-aligned-variable-switch" : "zstack-aligned-constant-switch",
        width: 40, height: 30
      ) {
        ZStack(alignment: .topLeading) {
          ZStack(alignment: .bottomTrailing) {
            red.swiftUI.frame(width: 20, height: 10)
            green.swiftUI.frame(width: 6, height: 6)
          }
        }
      } remote: {
        RemoteZStack(alignment: .topLeading) {
          RemoteSwitch(selection, alignment: .bottomTrailing) { selected in
            red.remote.frame(width: 20, height: 10)
            if selected { green.remote.frame(width: 6, height: 6) }
          }
        }
      }
    }

    private static func emptyAlignedSwitch(variable: Bool) -> ParityFixture {
      let selection = RemoteVariable("Selected", default: false)
      return ParityFixture(
        variable ? "hstack-empty-variable-switch" : "hstack-empty-constant-range",
        width: 40, height: 30
      ) {
        HStack(spacing: 8) {
          red.swiftUI.frame(width: 10, height: 10)
          green.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteHStack(spacing: 8) {
          red.remote.frame(width: 10, height: 10)
          if variable {
            RemoteSwitch(selection, alignment: .bottomTrailing) { selected in
              if selected { blue.remote.frame(width: 10, height: 10) }
            }
          } else {
            RemoteSwitch(RemoteInt(0), in: 0..<0, alignment: .bottomTrailing) { _ in
              blue.remote.frame(width: 10, height: 10)
            }
          }
          green.remote.frame(width: 10, height: 10)
        }
      }
    }

    private static var constrainedSpacer: ParityFixture {
      ParityFixture("hstack-spacer-flex", width: 100, height: 20) {
        HStack(spacing: 0) {
          Spacer(minLength: 60)
          green.swiftUI.frame(height: 10)
          red.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteHStack(spacing: 0) {
          RemoteSpacer(minLength: 60)
          green.remote.frame(height: 10).flexWeight(1)
          red.remote.frame(width: 10, height: 10)
        }
      }
    }

    /// The stack layouts: automatic and explicit spacing, spacers and their minimum lengths.
    static let stacks: [ParityFixture] = [
      alignedSwitch(variable: false),
      alignedSwitch(variable: true),
      emptyAlignedSwitch(variable: false),
      emptyAlignedSwitch(variable: true),
      ParityFixture("zstack-switch-keeps-default-alignment", width: 40, height: 30) {
        ZStack(alignment: .bottomTrailing) {
          ZStack(alignment: .topLeading) {
            red.swiftUI.frame(width: 20, height: 10)
            green.swiftUI.frame(width: 6, height: 6)
          }
        }
      } remote: {
        RemoteZStack(alignment: .bottomTrailing) {
          RemoteSwitch(RemoteBool(true)) { _ in
            red.remote.frame(width: 20, height: 10)
            green.remote.frame(width: 6, height: 6)
          }
        }
      },
      ParityFixture("zstack-if-follows-its-parent-alignment", width: 40, height: 30) {
        ZStack(alignment: .bottomTrailing) {
          if true {
            red.swiftUI.frame(width: 20, height: 10)
            green.swiftUI.frame(width: 6, height: 6)
          }
        }
      } remote: {
        RemoteZStack(alignment: .bottomTrailing) {
          RemoteIf(RemoteBool(RemoteVariable("Shown", default: true))) {
            red.remote.frame(width: 20, height: 10)
            green.remote.frame(width: 6, height: 6)
          }
        }
      },
      constrainedSpacer,
      ParityFixture("vstack-spacer-flex", width: 20, height: 100) {
        VStack(spacing: 0) {
          Spacer(minLength: 60)
          green.swiftUI.frame(width: 10)
          red.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack(spacing: 0) {
          RemoteSpacer(minLength: 60)
          green.remote.frame(width: 10).flexWeight(1)
          red.remote.frame(width: 10, height: 10)
        }
      },
      ParityFixture("vstack-automatic-spacing", width: 80, height: 100) {
        VStack {
          red.swiftUI.frame(width: 40, height: 20)
          green.swiftUI.frame(width: 20, height: 20)
          blue.swiftUI.frame(width: 30, height: 20)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 40, height: 20)
          green.remote.frame(width: 20, height: 20)
          blue.remote.frame(width: 30, height: 20)
        }
      },
      ParityFixture("hstack-automatic-spacing", width: 100, height: 60) {
        HStack {
          red.swiftUI.frame(width: 20, height: 40)
          green.swiftUI.frame(width: 20, height: 20)
        }
      } remote: {
        RemoteHStack {
          red.remote.frame(width: 20, height: 40)
          green.remote.frame(width: 20, height: 20)
        }
      },
      ParityFixture("vstack-leading-explicit-spacing", width: 80, height: 60) {
        VStack(alignment: .leading, spacing: 4) {
          red.swiftUI.frame(width: 40, height: 10)
          green.swiftUI.frame(width: 20, height: 10)
          blue.swiftUI.frame(width: 30, height: 10)
        }
      } remote: {
        RemoteVStack(alignment: .leading, spacing: 4) {
          red.remote.frame(width: 40, height: 10)
          green.remote.frame(width: 20, height: 10)
          blue.remote.frame(width: 30, height: 10)
        }
      },
      ParityFixture("hstack-bottom-zero-spacing", width: 60, height: 60) {
        HStack(alignment: .bottom, spacing: 0) {
          red.swiftUI.frame(width: 10, height: 30)
          green.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteHStack(alignment: .bottom, spacing: 0) {
          red.remote.frame(width: 10, height: 30)
          green.remote.frame(width: 10, height: 10)
        }
      },
      ParityFixture("hstack-spacer-no-automatic-gap", width: 140, height: 40) {
        HStack {
          red.swiftUI.frame(width: 20, height: 20)
          Spacer()
          green.swiftUI.frame(width: 20, height: 20)
          blue.swiftUI.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      } remote: {
        RemoteHStack {
          red.remote.frame(width: 20, height: 20)
          RemoteSpacer()
          green.remote.frame(width: 20, height: 20)
          blue.remote.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      },
      ParityFixture("vstack-flexible-member-automatic-spacing", width: 40, height: 140) {
        VStack {
          red.swiftUI.frame(width: 20, height: 20)
          green.swiftUI.frame(width: 20)
          blue.swiftUI.frame(width: 20, height: 20)
        }
        .frame(height: 120)
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 20, height: 20)
          green.remote.frame(width: 20).flexWeight(1)
          blue.remote.frame(width: 20, height: 20)
        }
        .frame(height: 120)
      },
      ParityFixture("vstack-spacer-no-automatic-gap", width: 40, height: 140) {
        VStack {
          red.swiftUI.frame(width: 20, height: 20)
          green.swiftUI.frame(width: 20, height: 20)
          Spacer()
          blue.swiftUI.frame(width: 20, height: 20)
        }
        .frame(height: 120)
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 20, height: 20)
          green.remote.frame(width: 20, height: 20)
          RemoteSpacer()
          blue.remote.frame(width: 20, height: 20)
        }
        .frame(height: 120)
      },
      ParityFixture("hstack-explicit-spacing-beside-spacer", width: 140, height: 40) {
        HStack(spacing: 6) {
          red.swiftUI.frame(width: 20, height: 20)
          Spacer()
          green.swiftUI.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      } remote: {
        RemoteHStack(spacing: 6) {
          red.remote.frame(width: 20, height: 20)
          RemoteSpacer()
          green.remote.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      },
      ParityFixture("hstack-spacer-in-custom-view", width: 140, height: 40) {
        HStack {
          red.swiftUI.frame(width: 20, height: 20)
          Gap()
          green.swiftUI.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      } remote: {
        RemoteHStack {
          red.remote.frame(width: 20, height: 20)
          RemoteGap()
          green.remote.frame(width: 20, height: 20)
        }
        .frame(width: 120)
      },
      ParityFixture("hstack-spacer-zero-min-length", width: 120, height: 40) {
        HStack {
          red.swiftUI.frame(width: 40, height: 20)
          Spacer(minLength: 0)
          green.swiftUI.frame(width: 40, height: 20)
        }
        .frame(width: 80)
      } remote: {
        RemoteHStack {
          red.remote.frame(width: 40, height: 20)
          RemoteSpacer(minLength: 0)
          green.remote.frame(width: 40, height: 20)
        }
        .frame(width: 80)
      },
      ParityFixture("custom-view-body-is-two-members", width: 80, height: 40) {
        HStack {
          TwoSquares(side: 12)
          blue.swiftUI.frame(width: 12, height: 12)
        }
      } remote: {
        RemoteHStack {
          RemoteTwoSquares(side: 12)
          blue.remote.frame(width: 12, height: 12)
        }
      },
      ParityFixture("builder-foreach-and-if", width: 100, height: 40) {
        HStack {
          ForEach(0..<3, id: \.self) { index in
            (index.isMultiple(of: 2) ? red : green).swiftUI.frame(width: 10, height: 10)
          }
          if Self.showsTrailingSquare {
            blue.swiftUI.frame(width: 10, height: 10)
          }
        }
      } remote: {
        RemoteHStack {
          RemoteForEach(0..<3) { index in
            (index.isMultiple(of: 2) ? red : green).remote.frame(width: 10, height: 10)
          }
          if Self.showsTrailingSquare {
            blue.remote.frame(width: 10, height: 10)
          }
        }
      },
      // Uneven gaps: each is written as the later member's padding on its leading side alone.
      ParityFixture("vstack-gap-as-one-edge-padding", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          Spacer().frame(height: Self.fixedSpacerLength)
          green.swiftUI.frame(width: 10, height: 10)
          blue.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteSpacer(length: RemoteFloat(Self.fixedSpacerLength))
          green.remote.frame(width: 10, height: 10)
          blue.remote.frame(width: 10, height: 10)
        }
      },
      ParityFixture("vstack-switch-empty-state", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          switch Self.selectedState {
          case .empty: EmptyView()
          case .square: green.swiftUI.frame(width: 10, height: 10)
          }
          blue.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteSwitch(RemoteVariable("state", default: Self.selectedState)) { state in
            switch state {
            case .empty: AnyRemoteView(EmptyRemoteView())
            case .square: AnyRemoteView(green.remote.frame(width: 10, height: 10))
            }
          }
          blue.remote.frame(width: 10, height: 10)
        }
      },
      // The gap before the last square depends on whether the hidden one is shown: a padding
      // expression on a member after a gone one.
      ParityFixture("vstack-hidden-member-after-fixed-spacer", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          Spacer().frame(height: Self.fixedSpacerLength)
          if Self.isConditionalShown { green.swiftUI.frame(width: 10, height: 10) }
          blue.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteSpacer(length: RemoteFloat(Self.fixedSpacerLength))
          RemoteIf(RemoteBool(RemoteVariable("shown", default: Self.isConditionalShown))) {
            green.remote.frame(width: 10, height: 10)
          }
          blue.remote.frame(width: 10, height: 10)
        }
      },
      // Five play-time members of two edge kinds: each gap is a chain of declared floats.
      ParityFixture("vstack-five-conditional-members", width: 40, height: 120) {
        VStack {
          ForEach(0..<Self.conditionalRun.count, id: \.self) { index in
            if Self.conditionalRun[index] {
              if let color = Self.conditionalColors[index] {
                color.swiftUI.frame(width: 10, height: 10)
              } else {
                Spacer().frame(height: Self.fixedSpacerLength)
              }
            }
          }
        }
      } remote: {
        RemoteVStack {
          RemoteForEach(0..<Self.conditionalRun.count) { index in
            RemoteIf(RemoteBool(RemoteVariable("run\(index)", default: Self.conditionalRun[index])))
            {
              if let color = Self.conditionalColors[index] {
                AnyRemoteView(color.remote.frame(width: 10, height: 10))
              } else {
                AnyRemoteView(RemoteSpacer(length: RemoteFloat(Self.fixedSpacerLength)))
              }
            }
          }
        }
      },
      ParityFixture("vstack-hidden-if-in-rounded-background", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          Group {
            if Self.isConditionalShown {
              green.swiftUI.frame(width: 10, height: 10)
              green.swiftUI.frame(width: 10, height: 10)
            }
          }
          .background(ParityColor.yellow.swiftUI, in: RoundedRectangle(cornerRadius: 2))
          blue.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteIf(RemoteBool(RemoteVariable("shown", default: Self.isConditionalShown))) {
            green.remote.frame(width: 10, height: 10)
            green.remote.frame(width: 10, height: 10)
          }
          .background(ParityColor.yellow.remote, in: .roundedRectangle(cornerRadius: 2))
          blue.remote.frame(width: 10, height: 10)
        }
      },
      // A view that shows itself inside a hidden branch: the branch's condition holds over it.
      ParityFixture("vstack-hidden-branch-over-own-visibility", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          if Self.isConditionalShown { green.swiftUI.frame(width: 10, height: 10) }
          blue.swiftUI.frame(width: 10, height: 10)
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteIf(RemoteBool(RemoteVariable("shown", default: Self.isConditionalShown))) {
            green.remote.frame(width: 10, height: 10)
              .visible(if: RemoteBool(RemoteVariable("ownShown", default: true)))
          }
          blue.remote.frame(width: 10, height: 10)
        }
      },
      // A hidden spacer at the top of a nested column: the outer gap is the square's.
      ParityFixture("vstack-nested-hidden-edge-spacer", width: 40, height: 80) {
        VStack {
          red.swiftUI.frame(width: 10, height: 10)
          VStack {
            if Self.isConditionalShown { Spacer(minLength: 0).frame(height: 0) }
            blue.swiftUI.frame(width: 10, height: 10)
          }
        }
      } remote: {
        RemoteVStack {
          red.remote.frame(width: 10, height: 10)
          RemoteVStack {
            RemoteIf(RemoteBool(RemoteVariable("shown", default: Self.isConditionalShown))) {
              RemoteSpacer(length: 0)
            }
            blue.remote.frame(width: 10, height: 10)
          }
        }
      },
    ]

    /// The state `vstack-switch-empty-state` selects while authoring.
    private static let selectedState = SwitchedState.empty
    /// The length of a fixed spacer in the conditional fixtures, in points.
    private static let fixedSpacerLength: CGFloat = 4
    /// Whether the conditional fixtures show their play-time member while authoring: hidden, so
    /// the players lay it out GONE.
    private static let isConditionalShown = false
    /// Which members of `vstack-five-conditional-members` are shown, and the colour of each square;
    /// `nil` is a fixed spacer.
    private static let conditionalRun = [true, true, false, true, true]
    private static let conditionalColors: [ParityColor?] = [.red, nil, .green, nil, .blue]

    /// The branch `builder-foreach-and-if` takes while authoring.
    private static let showsTrailingSquare = true
  }
#endif
