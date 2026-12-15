/// When a host re-resolves its frame from measured bound geometry: while layouts measure other than
/// `applied`, as AndroidX repaints while values change (CoreDocument.java:2276-2281 @eea249910d72).
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// Where the installed frame's refinement stands.
  private enum State: Equatable {
    /// No pass is known to be needed: a layout checks what it measures against `applied`.
    case settled
    /// A pass changed the frame laid out at host `size`, so the next paint checks it; a layout at
    /// another size checks it at once.
    case owed(size: NativeSwiftMeasuredSize)
    /// The host refused the pass resolved with `measured` at host `size`; it is not tried again
    /// until a layout measures something else or runs at another size, whatever frame is installed.
    case refused(size: NativeSwiftMeasuredSize, measured: Measurements)
  }

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  private var state = State.settled

  public init() {}

  /// Whether a pass changed the installed frame and no layout has checked it since.
  public var passIsOwed: Bool {
    guard case .owed = state else { return false }

    return true
  }

  /// Whether a layout at host `size` leaves the installed frame to the next paint.
  public func waitsForPaint(at size: NativeSwiftMeasuredSize) -> Bool {
    state == .owed(size: size)
  }

  /// A paint begins (a display refresh, a new frame, a capture's paint): its layout checks an owed
  /// pass.
  public mutating func paintBegan() {
    if passIsOwed { state = .settled }
  }

  /// Whether the installed frame needs a pass with what a layout at host `size` `measured`. A
  /// frame that needs none is settled.
  public mutating func needsPass(measured: Measurements, at size: NativeSwiftMeasuredSize) -> Bool {
    guard measured != applied else {
      state = .settled
      return false
    }
    return state != .refused(size: size, measured: measured)
  }

  /// The host installed the pass resolved with `measured` at host `size`.
  public mutating func passInstalled(measured: Measurements, at size: NativeSwiftMeasuredSize) {
    applied = measured
    state = .owed(size: size)
  }

  /// The host refused the pass resolved with `measured` at host `size`; the installed frame stays.
  public mutating func passRefused(measured: Measurements, at size: NativeSwiftMeasuredSize) {
    state = .refused(size: size, measured: measured)
  }
}
