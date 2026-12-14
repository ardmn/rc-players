/// When a host re-resolves its installed frame from the bound geometry a layout measured: one pass
/// per display refresh while the measurements change, as AndroidX `CoreDocument.paint` refines each
/// painted frame (CoreDocument.java:2445-2462 @eea249910d72).
@_spi(RemoteComposeController)
public struct NativeSwiftGeometryRefinement: Sendable {
  public typealias Measurements = [Int: NativeSwiftMeasuredSize]

  /// The most measurements a refinement remembers to find a cycle. A longer cycle keeps refining
  /// once per display refresh, which is what AndroidX does for every cycle; this many passes take
  /// one second at 60 Hz.
  static let rememberedMeasurementsLimit = 60

  /// The measurements the latest pass applied; every later frame resolves with them.
  public private(set) var applied: Measurements = [:]
  /// Whether the last pass changed the frame, so the next one waits for a display refresh.
  public private(set) var passIsOwed = false
  /// Whether the installed frame was resolved with `applied`.
  private var frameUsesApplied = false
  /// What the passes since the last new frame or resize applied, oldest first: measuring one again
  /// is a cycle, which goes idle instead of repeating forever.
  private(set) var appliedSinceNewFrame: [Measurements] = []
  /// Measurements whose pass the host refused for the installed frame, so it is reported once.
  private var refused: Measurements?

  public init() {}

  /// A frame that is not a refinement pass was installed (load, tick, input), resolved with
  /// `applied` when `usesApplied`: its refinement starts over.
  public mutating func frameInstalled(usesApplied: Bool) {
    frameUsesApplied = usesApplied
    refused = nil
    resized()
  }

  /// The host was resized: what earlier passes applied is no longer a cycle.
  public mutating func resized() {
    appliedSinceNewFrame.removeAll()
    passIsOwed = false
  }

  /// Whether the installed frame needs a pass with what a layout `measured`.
  public mutating func needsPass(measured: Measurements) -> Bool {
    passIsOwed = false
    let settled = frameUsesApplied && measured == applied
    return !settled && !appliedSinceNewFrame.contains(measured) && measured != refused
  }

  /// The host installed the pass resolved with `measured`; the next one is owed.
  public mutating func passInstalled(measured: Measurements) {
    if appliedSinceNewFrame.count == Self.rememberedMeasurementsLimit {
      appliedSinceNewFrame.removeFirst()
    }
    appliedSinceNewFrame.append(measured)
    applied = measured
    frameUsesApplied = true
    passIsOwed = true
  }

  /// The host refused the pass resolved with `measured`; the installed frame stays.
  public mutating func passRefused(measured: Measurements) { refused = measured }
}
