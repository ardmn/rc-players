#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI

  /// What a plain button is made around, when that is no view SwiftUI spaces.
  @MainActor enum ButtonLabel: CaseIterable {
    case none, emptyRow, spacer

    @ViewBuilder private var swiftUI: some View {
      switch self {
      case .none: EmptyView()
      case .emptyRow: HStack {}
      case .spacer: Spacer()
      }
    }

    var swiftUIButton: some View {
      Button(action: {}, label: { swiftUI }).buttonStyle(.plain)
    }

    private var remote: AnyRemoteView {
      switch self {
      case .none: AnyRemoteView(EmptyRemoteView())
      case .emptyRow: AnyRemoteView(RemoteHStack {})
      case .spacer: AnyRemoteView(RemoteSpacer())
      }
    }

    var remoteButton: RemoteButton<AnyRemoteView> {
      RemoteButton(action: .host(id: 1)) { remote }
    }
  }

  /// The label of a button that is shown while playing.
  enum ShownLabel: CaseIterable {
    case square, canvas, button
  }

  /// What a button is changed by from the outside.
  @available(macOS 13.0, *)
  @MainActor enum ButtonModifier: CaseIterable {
    case none, frameWidth, frameHeight, padding, leadingPadding

    private static let inset: CGFloat = 4

    @ViewBuilder func swiftUI(_ button: some View) -> some View {
      switch self {
      case .none: button
      case .frameWidth: button.frame(width: CGFloat(SpacingMember.side))
      case .frameHeight: button.frame(height: CGFloat(SpacingMember.side))
      case .padding: button.padding(Self.inset)
      case .leadingPadding: button.padding(.leading, Self.inset)
      }
    }

    func remote(_ button: some RemoteView) -> AnyRemoteView {
      switch self {
      case .none: AnyRemoteView(button)
      case .frameWidth: AnyRemoteView(button.frame(width: RemoteFloat(SpacingMember.side)))
      case .frameHeight: AnyRemoteView(button.frame(height: RemoteFloat(SpacingMember.side)))
      case .padding: AnyRemoteView(button.padding(RemoteFloat(Float(Self.inset))))
      case .leadingPadding: AnyRemoteView(button.padding(.leading, RemoteFloat(Float(Self.inset))))
      }
    }
  }
#endif
