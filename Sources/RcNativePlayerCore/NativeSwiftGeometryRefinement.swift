/// When a host re-resolves its installed frame from the bound geometry a layout measured: whenever
/// the frame was not resolved with what the layout measured, as AndroidX repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72).
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  /// Whether the last pass changed the frame, so the next one waits for a display refresh.
  public private(set) var passIsOwed = false
  /// Whether the installed frame was resolved with `applied`.
  private var frameUsesApplied = false
  /// Whether the host refused a pass for the installed frame, so it is reported once.
  private var passWasRefused = false
  /// The frame work of the passes installed since the frame was installed or a layout at a new
  /// size began.
  public private(set) var frameWorkSpent = 0
  /// The host size the latest layout ran at.
  private var layoutSize: NativeSwiftMeasuredSize?

  public init() {}

  /// A frame that is not a refinement pass was installed (load, tick, input), resolved with
  /// `applied` when `usesApplied`: its refinement starts over.
  public mutating func frameInstalled(usesApplied: Bool) {
    frameUsesApplied = usesApplied
    passWasRefused = false
    passIsOwed = false
    frameWorkSpent = 0
  }

  /// A host layout at `size` begins. A size other than the latest layout's, however the host got
  /// it (frame, bounds), refines at once with its own frame work and tries a refused pass again: it
  /// was refused at another size.
  public mutating func layingOut(at size: NativeSwiftMeasuredSize) {
    guard size != layoutSize else { return }

    layoutSize = size
    passWasRefused = false
    passIsOwed = false
    frameWorkSpent = 0
  }

  /// Starts a layout that `measured` the bound components. Returns whether the installed frame
  /// needs a pass with those measurements; that pass stays owed until the host installs or refuses
  /// it.
  public mutating func beginLayout(measured: Measurements) -> Bool {
    let settled = frameUsesApplied && measured == applied
    passIsOwed = !settled && !passWasRefused
    return passIsOwed
  }

  /// The host installed the pass resolved with `measured`, which cost `work`; the next one is owed.
  public mutating func passInstalled(measured: Measurements, work: Int) {
    frameWorkSpent += work
    applied = measured
    frameUsesApplied = true
    passIsOwed = true
  }

  /// The host refused a pass; the installed frame stays.
  public mutating func passRefused() {
    passWasRefused = true
    passIsOwed = false
  }
}
