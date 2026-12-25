#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI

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
#endif
