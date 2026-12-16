import Testing

/// The cells whose Swift paints differ from AndroidX View-player goldens, each phase with its cause.
/// A listed phase that starts to match fails the suite, so a fix updates `outcomes`.
enum CanvasAndroidXKnownIssues {
  typealias Matrix = CanvasWireOrderMatrix

  /// The AndroidX revision the goldens are recorded at.
  static let androidxRevision = "eea249910d72"

  /// Why a cell differs from AndroidX; the raw value is its code in `outcomes`.
  enum Group: Character {
    /// The Swift decoder refuses a function body: the `FloatFunctionCall` (opcode 166) in a canvas,
    /// or a matrix or image operation inside the `FloatFunctionDefine` body.
    case functionBodyRefused = "x"
    /// A read sees the canvas's last write of the id, not the write before it in wire order.
    case readsLastWriteNotWireOrder = "w"
    /// A read before its writer (or a chain of them) sees what this frame's first pass computed;
    /// AndroidX sees what its previous pass, the layout pass, left.
    case forwardReadSeesFirstPass = "f"
    /// A canvas counter: AndroidX steps it on every pass, several on the first frame and around a
    /// resize; Swift computes it from its seed per layout, so at rest it does not advance.
    case counterStepsPerPass = "c"
    /// A conditional, or a rootless draw, reads the canvas's own write over a host write, click
    /// action or `RUN_ACTION` override; AndroidX keeps the override.
    case overrideLosesToCanvasWrite = "o"
    /// The View player applies a rootless document's operations once at load; Swift runs them in
    /// wire order every frame.
    case rootAppliedOnceAtLoad = "r"
    /// A click during a size animation reads the value the last paint computed at the shown width;
    /// Swift's was computed at the laid-out width.
    case clickReadsLaidOutWidth = "k"
    /// A literal `FloatConstant` in a canvas is a value the Swift decoder seeds at load; AndroidX
    /// writes it at its wire position on every pass, after the steps before it.
    case canvasConstantSeededAtLoad = "l"
    /// The cell's AndroidX output depends on the matrix stamp's float step (`nanoTime * 1E9f`):
    /// at 100 h of uptime two frames share a stamp and it differs from these goldens, which a
    /// 60 fps device model reproduces at every uptime measured, 10 s to 30 h (generate_goldens.py).
    /// Swift's difference in these cells is the counter's (`counterStepsPerPass`).
    case stampStepSensitive = "t"
    /// Mid-motion AndroidX paints at the box's shown width; the Swift core lays out and paints at
    /// the target width (painting at shown sizes is the layout-animation redo's job).
    case paintsAtLaidOutWidth = "s"

    var reason: Comment {
      switch self {
      case .functionBodyRefused: "the decoder refuses a function body"
      case .readsLastWriteNotWireOrder: "a read sees the canvas's last write, not wire order"
      case .forwardReadSeesFirstPass: "a forward read sees the first pass, not the layout pass"
      case .counterStepsPerPass: "a canvas counter steps per pass in AndroidX, not at rest in Swift"
      case .overrideLosesToCanvasWrite: "a host, click or RUN_ACTION override loses to the canvas"
      case .rootAppliedOnceAtLoad: "the View player applies rootless operations once at load"
      case .clickReadsLaidOutWidth: "a click mid-motion reads the laid-out width's value"
      case .canvasConstantSeededAtLoad: "Swift seeds a canvas constant at load, not in wire order"
      case .stampStepSensitive: "AndroidX output depends on the stamp float step"
      case .paintsAtLaidOutWidth: "mid-motion Swift paints at the laid-out width"
      }
    }
  }

  /// The code of a phase that matches AndroidX, and of a cell the matrix leaves out.
  static let matchCode: Character = "."
  static let absentCode: Character = "-"

  /// Per matrix row `shape-writer-other`, one code pair per `Reader.allCases`: at rest, then
  /// mid-motion. Rows that match on every phase, and `functionBody` rows (all refused), are left out.
  static let outcomes: [String: String] = [
    "canvasInLayout-plainStep-none": ".s .s .s .s ff .s .. ks ff .s",
    "canvasInLayout-plainStep-earlierStep": "ww .s ww .s .. .s .. ks .. .s",
    "canvasInLayout-plainStep-laterStep": "ww ww ww ww ff .s .. .. ff .s",
    "canvasInLayout-plainStep-runActionEachFrame": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-plainStep-clickAction": ".. .. .. .. f. .. oo .. f. ..",
    "canvasInLayout-plainStep-hostWrite": ".. .. .. .. f. .. oo .. f. ..",
    "canvasInLayout-plainStep-stepReadingUnsetID": "ww .s ww .s .. .s .. ks .. .s",
    "canvasInLayout-forwardChain-none": "fs fs fs fs ff fs f. ff ff fs",
    "canvasInLayout-forwardChain-earlierStep": "ww ws ww ws .. fs f. ff .. fs",
    "canvasInLayout-forwardChain-laterStep": "ww ww ww ww ff fs f. .. ff fs",
    "canvasInLayout-forwardChain-runActionEachFrame": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-forwardChain-clickAction": ".. f. .. f. f. f. oo .. f. f.",
    "canvasInLayout-forwardChain-hostWrite": ".. f. .. f. f. f. oo .. f. f.",
    "canvasInLayout-forwardChain-stepReadingUnsetID": "ww ws ww ws .. fs f. ff .. fs",
    "canvasInLayout-selfCounter-none": "cc cc cc cc cc cc .. cc cc cc",
    "canvasInLayout-selfCounter-earlierStep": "cc .. cc .. .. .. cc .. .. ..",
    "canvasInLayout-selfCounter-laterStep": "cc cc cc cc cc cc cc .. cc cc",
    "canvasInLayout-selfCounter-runActionEachFrame": ".. .. .. .. .. .. cc .. .. ..",
    "canvasInLayout-selfCounter-clickAction": ".. c. .. c. c. c. cc .. c. c.",
    "canvasInLayout-selfCounter-hostWrite": ".. c. .. c. c. c. cc .. c. c.",
    "canvasInLayout-selfCounter-stepReadingUnsetID": "cc .. cc .. .. .. cc .. .. ..",
    "canvasInLayout-cycle-none": "cc cc cc cc cc cc cc cc cc cc",
    "canvasInLayout-cycle-earlierStep": "cc cc cc cc .. cc cc cc .. cc",
    "canvasInLayout-cycle-laterStep": "cc cc cc cc cc cc cc .. cc cc",
    "canvasInLayout-cycle-runActionEachFrame": ".. .. .. .. .. .. cc .. .. ..",
    "canvasInLayout-cycle-clickAction": ".. c. .. c. c. c. cc .. c. c.",
    "canvasInLayout-cycle-hostWrite": ".. c. .. c. c. c. cc .. c. c.",
    "canvasInLayout-cycle-stepReadingUnsetID": "cc cc cc cc .. cc cc cc .. cc",
    "canvasInLayout-inCanvasConstant-earlierStep": ".. ll .. ll .. ll .. ll .. ll",
    "canvasInLayout-inCanvasConstant-laterStep": ".. ll .. ll .. ll .. .. .. ll",
    "canvasInLayout-inCanvasConstant-runActionEachFrame": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-inCanvasConstant-clickAction": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-inCanvasConstant-hostWrite": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-inCanvasConstant-stepReadingUnsetID": ".. ll .. ll .. ll .. ll .. ll",
    "canvasInLayout-matrixProduct-none": ".f .s .f .s fs .s .. ks fs .s",
    "canvasInLayout-matrixProduct-earlierStep": "ww .s ww .s .. .s .. ks .. .s",
    "canvasInLayout-matrixProduct-laterStep": "ww ww ww ww ww .s .. .. ww .s",
    "canvasInLayout-matrixProduct-runActionEachFrame": ".. .. .. .. .. .. oo .. .. ..",
    "canvasInLayout-matrixProduct-clickAction": ".. .. .. .. f. .. oo .. f. ..",
    "canvasInLayout-matrixProduct-hostWrite": ".. .. .. .. f. .. oo .. f. ..",
    "canvasInLayout-matrixProduct-stepReadingUnsetID": "ww .s ww .s .. .s .. ks .. .s",
    "canvasInLayout-paintDataField-none": ".. .s -- -- -- -- -- -- -- --",
    "canvasInLayout-paintDataField-earlierStep": ".. .s -- -- -- -- -- -- -- --",
    "canvasInLayout-paintDataField-laterStep": ".. .s -- -- -- -- -- -- -- --",
    "canvasInLayout-imageAttribute-none": "f. .. f. .. f. .. .. .. f. ..",
    "canvasInLayout-imageAttribute-earlierStep": "ww .. ww .. .. .. .. .. .. ..",
    "canvasInLayout-imageAttribute-laterStep": ".. ww .. ww .. .. .. .. .. ..",
    "canvasInLayout-imageAttribute-clickAction": "f. .. f. .. f. .. .. .. f. ..",
    "canvasInLayout-imageAttribute-hostWrite": "f. .. f. .. f. .. .. .. f. ..",
    "canvasInLayout-imageAttribute-stepReadingUnsetID": "ww .. ww .. .. .. .. .. .. ..",
    "drawingAtRoot-plainStep-none": ".. .. .. .. f. .. .. -- f. ..",
    "drawingAtRoot-forwardChain-none": "f. f. r. f. f. f. .. -- f. f.",
    "drawingAtRoot-selfCounter-none": "c. c. c. c. t. t. .. -- c. c.",
    "drawingAtRoot-cycle-none": "c. c. c. c. t. t. c. -- c. c.",
    "drawingAtRoot-matrixProduct-none": ".. .. .. .. f. .. .. -- f. ..",
    "drawingAtRoot-imageAttribute-none": "f. .. r. .. f. .. .. -- f. ..",
    "drawingAtRoot-plainStep-runActionEachFrame": "-- o. -- -- -- -- -- -- -- --",
  ]

  static func atRest(_ cell: Matrix.Cell) -> Group? { group(cell, phase: 0) }
  static func midMotion(_ cell: Matrix.Cell) -> Group? { group(cell, phase: 1) }

  /// The group of `cell` at the code pair's `phase`: 0 at rest, 1 mid-motion.
  private static func group(_ cell: Matrix.Cell, phase: Int) -> Group? {
    if cell.shape == .functionBody { return .functionBodyRefused }
    let row = "\(cell.shape.rawValue)-\(cell.writer.rawValue)-\(cell.other.rawValue)"
    guard let readerIndex = Matrix.Reader.allCases.firstIndex(of: cell.reader),
      let codes = outcomes[row]?.split(separator: " ")[safe: readerIndex].map(Array.init),
      let code = codes[safe: phase]
    else { return nil }
    return Group(rawValue: code)
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
