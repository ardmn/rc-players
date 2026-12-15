/// When a host re-resolves its installed frame from the bound geometry a layout measured: whenever
/// the frame was not resolved with what the layout measured, as AndroidX repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72). Every frame the host installs is
/// resolved with `applied`.
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// Where the installed frame's refinement stands.
  private enum State: Equatable {
    /// No pass is known to be needed: a layout checks what it measures against `applied`.
    case settled
    /// A pass changed the installed frame, so the next paint checks whether it needs another.
    case owed
    /// The host refused the pass resolved with `measured` at host `size`; it is not tried again
    /// until a layout measures something else or runs at another size, whatever frame is installed.
    case refused(size: NativeSwiftMeasuredSize, measured: Measurements)
  }

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  private var state = State.settled

  public init() {}

  /// Whether a pass changed the installed frame and no layout has checked it since.
  public var passIsOwed: Bool { state == .owed }

  /// Whether the installed frame needs a pass with what a layout at host `size` `measured`. A
  /// frame that needs none is settled.
  public mutating func needsPass(measured: Measurements, at size: NativeSwiftMeasuredSize) -> Bool {
    guard measured != applied else {
      state = .settled
      return false
    }
    return state != .refused(size: size, measured: measured)
  }

  /// The host installed the pass resolved with `measured`.
  public mutating func passInstalled(measured: Measurements) {
    applied = measured
    state = .owed
  }

  /// The host refused the pass resolved with `measured` at host `size`; the installed frame stays.
  public mutating func passRefused(measured: Measurements, at size: NativeSwiftMeasuredSize) {
    state = .refused(size: size, measured: measured)
  }
}
