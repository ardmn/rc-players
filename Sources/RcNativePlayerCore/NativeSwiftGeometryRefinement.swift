/// When a host re-resolves its installed frame from the bound geometry a layout measured: while the
/// measurements change, as AndroidX `CoreDocument.paint` refines each painted frame
/// (CoreDocument.java:2445-2462 @eea249910d72), and until they cycle, the player's own bound.
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  /// Whether the installed frame was resolved with `applied`.
  private var frameUsesApplied = false
  /// Brent's cycle detection (Brent, BIT 20, 1980): a measurement that a cycle repeats, moved to
  /// the latest pass after a doubling `cycleSearchLength`; finds a cycle within passes
  /// proportional to its start offset plus its period.
  private var cycleCandidate: Measurements?
  private var cycleSearchLength = 1
  private var passesSinceCycleCandidate = 0
  /// Whether the host refused a pass for the installed frame, so it is reported once.
  private var passWasRefused = false
  /// The host size the latest layout ran at.
  private var layoutSize: NativeSwiftMeasuredSize?

  public init() {}

  /// A frame that is not a refinement pass was installed (load, tick, input), resolved with
  /// `applied` when `usesApplied`: its refinement starts over.
  public mutating func frameInstalled(usesApplied: Bool) {
    frameUsesApplied = usesApplied
    resized()
  }

  /// A host layout at `size` begins. A size other than the latest layout's, however the host got
  /// it (frame, bounds), starts the refinement over: what earlier passes applied or refused was
  /// for another size.
  public mutating func layingOut(at size: NativeSwiftMeasuredSize) {
    guard size != layoutSize else { return }

    layoutSize = size
    resized()
  }

  private mutating func resized() {
    cycleCandidate = nil
    cycleSearchLength = 1
    passesSinceCycleCandidate = 0
    passWasRefused = false
  }

  /// Starts a layout that `measured` the bound components. Returns whether the installed frame
  /// needs a pass with those measurements.
  public func beginLayout(measured: Measurements) -> Bool {
    let settled = frameUsesApplied && measured == applied
    return !settled && measured != cycleCandidate && !passWasRefused
  }

  /// The host installed the pass resolved with `measured`.
  public mutating func passInstalled(measured: Measurements) {
    passesSinceCycleCandidate += 1
    if passesSinceCycleCandidate == cycleSearchLength {
      cycleCandidate = measured
      cycleSearchLength *= 2
      passesSinceCycleCandidate = 0
    }
    applied = measured
    frameUsesApplied = true
  }

  /// The host refused a pass; the installed frame stays.
  public mutating func passRefused() { passWasRefused = true }
}
