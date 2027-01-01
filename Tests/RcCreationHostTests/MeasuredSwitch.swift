#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI

  /// SwiftUI's `Toggle` in a row of 300 points, in points from the row's top left corner: its frames
  /// in iOS 26.4 with the look from before iOS 26, and in iOS 27.2.
  struct MeasuredSwitch {
    let track: PartFrame
    let thumbWhenOn: PartFrame
    let thumbWhenOff: PartFrame
    /// The room of a title, which a longer one fills.
    let titleWidth: Double
    /// Right to left: where the same parts begin.
    let rightToLeftTitle: Double
    let rightToLeftTrack = 0.0

    var rowHeight: Double { track.height }

    func thumb(isOn: Bool) -> PartFrame { isOn ? thumbWhenOn : thumbWhenOff }

    /// Empty at the left and at the right of the thumb, inside the track.
    func thumbInsets(isOn: Bool, rightToLeft: Bool = false) -> [Double] {
      let thumb = thumb(isOn: isOn)
      let insets: [Double] = [thumb.x - track.x, track.maxX - thumb.maxX]
      return rightToLeft ? insets.reversed() : insets
    }

    static let iOS18 = MeasuredSwitch(
      track: PartFrame(x: 251, y: 0, width: 51, height: 31),
      thumbWhenOn: PartFrame(x: 273, y: 2, width: 27, height: 27),
      thumbWhenOff: PartFrame(x: 253, y: 2, width: 27, height: 27),
      titleWidth: 243, rightToLeftTitle: 57)

    static let iOS27 = MeasuredSwitch(
      track: PartFrame(x: 239, y: 0, width: 63, height: 28),
      thumbWhenOn: PartFrame(x: 263, y: 2, width: 37, height: 24),
      thumbWhenOff: PartFrame(x: 241, y: 2, width: 37, height: 24),
      titleWidth: 231, rightToLeftTitle: 69)
  }

  /// The theme a document is made in, outside the view.
  enum SwitchTheme: CaseIterable, Sendable {
    case none, iOS18, iOS27, vibrant

    static let systems: [SwitchTheme] = [.iOS18, .iOS27]

    var measured: MeasuredSwitch {
      switch self {
      case .none, .iOS18, .vibrant: .iOS18
      case .iOS27: .iOS27
      }
    }

    func applied(to view: some RemoteView) -> AnyRemoteView {
      switch self {
      case .none: AnyRemoteView(view)
      case .iOS18: AnyRemoteView(view.appleTheme(.iOS18))
      case .iOS27: AnyRemoteView(view.appleTheme(.iOS27))
      case .vibrant: AnyRemoteView(view.appleTheme(.vibrant))
      }
    }
  }

  extension SwitchPlayer {
    static let variableName = "on"

    static func toggle(isOn: Bool, title: RemoteString = "On") -> RemoteToggle {
      RemoteToggle(title, isOn: RemoteVariable(variableName, default: isOn))
    }

    /// One switch in a row of 300 points of a document made in `theme`.
    init(in theme: SwitchTheme, isOn: Bool) throws {
      try self.init { theme.applied(to: Self.toggle(isOn: isOn)) }
    }
  }
#endif
