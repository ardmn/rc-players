/// When a host re-resolves its installed frame from the bound geometry a layout measured: whenever
/// the frame was not resolved with what the layout measured, as AndroidX repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72).
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  /// Whether the installed frame was resolved with `applied`.
  private var frameUsesApplied = false
  /// Whether the host refused a pass for the installed frame, so it is reported once.
  private var passWasRefused = false
  /// The host size the latest layout ran at.
  private var layoutSize: NativeSwiftMeasuredSize?

  public init() {}

  /// A frame that is not a refinement pass was installed (load, tick, input), resolved with
  /// `applied` when `usesApplied`: its refinement starts over.
  public mutating func frameInstalled(usesApplied: Bool) {
    frameUsesApplied = usesApplied
    passWasRefused = false
  }

  /// A host layout at `size` begins. A size other than the latest layout's, however the host got
  /// it (frame, bounds), tries a refused pass again: it was refused at another size.
  public mutating func layingOut(at size: NativeSwiftMeasuredSize) {
    guard size != layoutSize else { return }

    layoutSize = size
    passWasRefused = false
  }

  /// Starts a layout that `measured` the bound components. Returns whether the installed frame
  /// needs a pass with those measurements.
  public func beginLayout(measured: Measurements) -> Bool {
    let settled = frameUsesApplied && measured == applied
    return !settled && !passWasRefused
  }

  /// The host installed the pass resolved with `measured`.
  public mutating func passInstalled(measured: Measurements) {
    applied = measured
    frameUsesApplied = true
  }

  /// The host refused a pass; the installed frame stays.
  public mutating func passRefused() { passWasRefused = true }
}
