/// When a host re-resolves its installed frame from the bound geometry a layout measured: while the
/// measurements change and do not cycle, as AndroidX `CoreDocument.paint` refines each painted frame
/// (CoreDocument.java:2445-2462 @eea249910d72).
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  /// Whether the last pass changed the frame, so the next one waits for a display refresh.
  public private(set) var passIsOwed = false
  /// Whether the installed frame was resolved with `applied`.
  private var frameUsesApplied = false
  /// Brent's cycle detection (R. P. Brent, "An improved Monte Carlo factorization algorithm",
  /// BIT 20, 1980): a pass applied since the last new frame or resize, which a later measurement
  /// repeats when the passes cycle. It moves to the latest pass after `cycleSearchLength` passes,
  /// a length that doubles each time, so any cycle is found within three times its period.
  private var cycleCandidate: Measurements?
  private var cycleSearchLength = 1
  private var passesSinceCycleCandidate = 0
  /// Whether the host refused a pass for the installed frame, so it is reported once.
  private var passWasRefused = false

  public init() {}

  /// A frame that is not a refinement pass was installed (load, tick, input), resolved with
  /// `applied` when `usesApplied`: its refinement starts over.
  public mutating func frameInstalled(usesApplied: Bool) {
    frameUsesApplied = usesApplied
    resized()
  }

  /// The host was resized: what earlier passes applied is no longer a cycle.
  public mutating func resized() {
    cycleCandidate = nil
    cycleSearchLength = 1
    passesSinceCycleCandidate = 0
    passWasRefused = false
    passIsOwed = false
  }

  /// Whether the installed frame needs a pass with what a layout `measured`.
  public mutating func needsPass(measured: Measurements) -> Bool {
    passIsOwed = false
    let settled = frameUsesApplied && measured == applied
    return !settled && measured != cycleCandidate && !passWasRefused
  }

  /// The host installed the pass resolved with `measured`; the next one is owed.
  public mutating func passInstalled(measured: Measurements) {
    passesSinceCycleCandidate += 1
    if passesSinceCycleCandidate == cycleSearchLength {
      cycleCandidate = measured
      cycleSearchLength *= 2
      passesSinceCycleCandidate = 0
    }
    applied = measured
    frameUsesApplied = true
    passIsOwed = true
  }

  /// The host refused a pass; the installed frame stays.
  public mutating func passRefused() { passWasRefused = true }
}
