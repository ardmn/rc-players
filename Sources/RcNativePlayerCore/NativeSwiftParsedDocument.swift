import Foundation

/// A numeric value the document settles at decode time, as it declared it.
enum ParsedNumericConstant {
  case float(id: Int, value: Float)
  case integer(id: Int, value: Int)

  var id: Int {
    switch self {
    case .float(let constantID, _), .integer(let constantID, _): constantID
    }
  }
}

/// One value operation a resolution runs (`RcPlayerState.applyContentStateOperation`). A step
/// reads later steps' numbers and colours from the last resolution; texts restart each one.
enum ParsedResolutionStep {
  case floatExpression(ParsedFloatExpression)
  case integerExpression(id: Int, ParsedIntegerExpression)
  case colorExpression(ParsedColorExpression)
  /// `ColorTheme`: light unless dark is requested (Kotlin picks dark for anything but light).
  case colorTheme(id: Int, light: UInt32, dark: UInt32)
  case colorAttribute(ParsedColorAttribute)
  /// `ImageAttribute`: a bitmap's declared width or height.
  case imageSize(id: Int, value: Float)
  case idLookup(ParsedIdLookup)
  case dataMapLookup(ParsedDataMapLookup)
  case text(ParsedTextOperation)
  /// `TextLength`, and `TextAttribute`'s length selector.
  case textLength(ParsedTextLength)
  case timeAttribute(ParsedTimeAttribute)
  case matrixVectorMath(ParsedMatrixVectorMath)
  // Boxed: a paint outsizes the value cases, and every walk copies each step.
  indirect case paintData(ParsedPaintDataStep)
  case draw(ParsedCanvasDraw)
  /// `MatrixExpression`: its 4x4 value at its wire position, for the matrix's readers.
  case matrixExpression(ParsedMatrixExpression)
  case constant(ParsedCanvasConstant)
  /// A `RUN_ACTION` body that follows a component, run where it stands on every paint
  /// (eea249910d72 RunActionOperation.java:80-98); `index` is its place in `runActions`.
  case runAction(index: Int, actions: [ParsedAction])

  /// A visitor over the ids the step writes; `isNumeric` is false for a colour or a text. A data-map
  /// lookup counts as numeric: only its entry, picked at run time, says which it writes.
  func forEachOutputID(_ body: (_ id: Int, _ isNumeric: Bool) -> Void) {
    switch self {
    case .floatExpression(let expression): body(expression.id, true)
    case .integerExpression(let outputID, _), .imageSize(let outputID, _): body(outputID, true)
    case .colorExpression(let expression): body(expression.outputID, false)
    case .colorTheme(let outputID, _, _): body(outputID, false)
    case .colorAttribute(let attribute): body(attribute.outputID, true)
    case .idLookup(let lookup): body(lookup.outputID, true)
    case .dataMapLookup(let lookup): body(lookup.outputID, true)
    case .text(let operation): body(operation.outputID, false)
    case .textLength(let length): body(length.outputID, true)
    case .timeAttribute(let attribute): body(attribute.outputID, true)
    case .matrixVectorMath(let operation):
      for outputID in operation.outputIDs { body(outputID, true) }
    case .matrixExpression(let expression): body(expression.id, false)
    case .constant(let constant):
      switch constant {
      case .float, .integer: body(constant.valueID, true)
      case .color, .text: body(constant.valueID, false)
      }
    case .runAction(_, let actions):
      for output in actions.lazy.compactMap(\.output) { body(output.valueID, output.isNumeric) }
    // Their results are the frame's `framePaints` and `frameDraws`, not values.
    case .paintData, .draw: break
    }
  }

  /// A visitor over the value ids the step reads when it runs; a `RUN_ACTION` reads its
  /// expressions in `floatExpressions` and `integerExpressions`.
  func forEachInputID(
    idLists: [Int: [Int]], dataMaps: [Int: [String: (type: Int, valueID: Int)]],
    floatExpressions: [Int: ParsedFloatExpression],
    integerExpressions: [Int: ParsedIntegerExpression], _ body: (Int) -> Void
  ) {
    func words(_ floatWords: [UInt32]) {
      for floatWord in floatWords {
        if let inputID = NativeSwiftFloatExpression.referenceID(floatWord) { body(inputID) }
      }
    }
    switch self {
    case .floatExpression(let expression):
      // An animated float writes its eased value there, which no input moves.
      if expression.animationWords == nil { words(expression.words) }
    case .integerExpression(_, let expression):
      _ = NativeSwiftIntegerExpression.references(
        where: {
          body($0)
          return false
        }, mask: expression.mask, tokens: expression.tokens)
    case .colorExpression(let expression):
      typealias Mode = NativeSwiftColorExpressionMode
      words(expression.floatWords)
      let mode = expression.mode
      if (Mode.colorColorInterpolate...Mode.idIDInterpolate).contains(mode) {
        if mode & Mode.idColorInterpolate != 0 { body(expression.first) }
        if mode & Mode.colorIDInterpolate != 0 { body(expression.second) }
      }
    case .colorAttribute(let attribute): body(attribute.colorID)
    case .idLookup(let lookup): words([lookup.index])
    case .dataMapLookup(let lookup):
      body(lookup.keyTextID)
      // The key picks the entry at run time, so every entry's value is read.
      if let entries = dataMaps[lookup.mapID]?.values {
        for entry in entries { body(entry.valueID) }
      }
    case .text(let operation):
      operation.textInputs(idLists: idLists).forEach(body)
      switch operation {
      case .fromFloat(let conversion): words([conversion.value])
      case .lookupInt(let lookup): body(lookup.indexID)
      case .lookup(let lookup): words([lookup.index])
      case .transform(let transform), .subtext(let transform):
        words([transform.start, transform.length])
      case .merge: break
      }
    case .textLength(let length): body(length.textID)
    case .matrixVectorMath(let operation):
      words(operation.inputWords)
      body(operation.matrixID)
    case .matrixExpression(let expression):
      // A matrix operator is NaN-encoded past the float operators, so it would read as an id.
      words(expression.words.filter { NativeSwiftMatrixExpression.referenceID(word: $0) != nil })
    case .paintData(let step): step.paint.forEachReference(body)
    case .draw(let draw): draw.node.commands[draw.commandIndex].forEachDrawInput(body)
    case .runAction(_, let actions):
      for action in actions {
        action.forEachInputID(
          floatExpressions: floatExpressions, integerExpressions: integerExpressions, body)
      }
    // A time attribute reads longs and the clock, which no step writes.
    case .colorTheme, .imageSize, .timeAttribute, .constant: break
    }
  }

  /// Whether a float expression reads an id that it or a later step writes last.
  /// O(steps + float expression words), once per decode.
  static func floatExpressionsReadForward(_ steps: [ParsedResolutionStep]) -> Bool {
    // A document without float expressions needs no writer table.
    let hasFloatExpression = steps.contains {
      if case .floatExpression = $0 { true } else { false }
    }
    guard hasFloatExpression else { return false }
    var lastWriterIndex: [Int: Int] = [:]
    lastWriterIndex.reserveCapacity(steps.count)
    for (index, step) in steps.enumerated() {
      step.forEachOutputID { outputID, isNumeric in
        if isNumeric { lastWriterIndex[outputID] = index }
      }
    }
    let floatExpressions = steps.enumerated().lazy.compactMap { index, step in
      if case .floatExpression(let expression) = step { (index, expression) } else { nil }
    }
    return floatExpressions.contains { index, expression in
      expression.words.lazy.compactMap(NativeSwiftFloatExpression.referenceID).contains { id in
        lastWriterIndex[id].map { $0 >= index } ?? false
      }
    }
  }

  /// Whether the step is a canvas read: a draw or a `PaintData`.
  var isCanvasRead: Bool {
    switch self {
    case .draw, .paintData: true
    default: false
    }
  }
}

/// A `PaintData` outside a function body as a resolution step: AndroidX `PaintBundle`'s
/// `updateVariables` then `apply` (eea249910d72 PaintBundle.java:1521-1546 and :198-204), so each
/// field it sets keeps the value its references had here.
struct ParsedPaintDataStep {
  /// Its index in the session's `framePaints`.
  let ordinal: Int
  /// The bundle's words, applied over the paint `previous` fixed.
  let words: [Int]
  /// The bundle's byte offset, for errors.
  let offset: Int
  /// The ordinal of the `PaintData` step before it; nil over the default paint.
  let previous: Int?
  /// The bundle applied to the default paint: the fields it sets, and so the ids it reads.
  let paint: ParsedPaint
}

/// A draw outside a function body as a resolution step: AndroidX applies it after the operations
/// before it in wire order (eea249910d72 CanvasLayout.java:214-229).
struct ParsedCanvasDraw {
  /// Its index in the session's `frameDraws`.
  let ordinal: Int
  let node: ParsedNode
  /// Its index in `node.commands`.
  let commandIndex: Int
}

/// A data constant inside canvas content, which AndroidX re-applies before the operations after it
/// on every paint (CanvasLayout.java:214-229), unlike a top-level one, loaded once.
enum ParsedCanvasConstant {
  case float(id: Int, value: Float)
  case integer(id: Int, value: Int)
  case color(id: Int, argb: UInt32)
  case text(id: Int, text: String)

  var valueID: Int {
    switch self {
    case .float(let constantID, _), .integer(let constantID, _), .color(let constantID, _),
      .text(let constantID, _):
      constantID
    }
  }
}

struct ParsedDocument {
  let width: Int
  let height: Int
  let density: Float
  let densityBehavior: Int
  let root: ParsedNode
  let nodes: [Int: ParsedNode]
  let texts: [Int: String]
  let floats: [Int: Float]
  let colors: [Int: UInt32]
  let integers: [Int: Int]
  /// Literal `FloatConstant`s and `IntegerConstant`s in wire order: one id may hold both, loaded
  /// in order as `RcSeedValues.load` does, which the two maps above cannot express.
  let numericConstants: [ParsedNumericConstant]
  /// What a resolution runs, in wire order; see `ParsedResolutionStep`.
  let resolutionSteps: [ParsedResolutionStep]
  /// The last integer expression declared at each id, for an action that evaluates one by id.
  let integerExpressions: [Int: ParsedIntegerExpression]
  let namedVariables: [String: ParsedNamedVariable]
  let expressions: [ParsedFloatExpression]
  /// The last float expression declared at each id, for an action that evaluates one by id.
  let floatExpressions: [Int: ParsedFloatExpression]
  let componentValues: [ParsedComponentValue]
  /// Epoch-millisecond instants declared with `LongConstant`.
  let longConstants: [Int: Int64]
  /// `BooleanConstant` values; retained as the reference retains them, read by nothing yet.
  let booleanConstants: [Int: Bool]
  let timeAttributes: [ParsedTimeAttribute]
  let images: [Int: ParsedImageResource]
  let sounds: [Int: ParsedSound]
  let clickAreas: [ParsedClickArea]
  let frameEffects: [ParsedFrameEffect]
  /// For each text an action can recompute, the one operation that produces it (`producers`).
  let textProducers: [Int: ParsedTextOperation]
  let idLists: [Int: [Int]]
  let floatLists: [Int: [UInt32]]
  let floatListUpdates: [Int: [(index: UInt32, value: UInt32)]]
  let dynamicFloatLists: [Int: ParsedDynamicFloatList]
  let dataMaps: [Int: [String: (type: Int, valueID: Int)]]
  let matrixConstants: [Int: NativeSwiftMatrixSnapshot]
  let matrixExpressions: [Int: ParsedMatrixExpression]
  /// The 4x4 values of the top-level `MatrixExpression`s that read no variable, loaded once.
  let loadedMatrixValues: [Int: [Float]]
  let animationSpecs: [Int: NativeSwiftAnimationSpec]
  let animationSpecOrder: [Int]
  let pathIDs: Set<Int>
  let pathTweenIDs: Set<Int>
  let accessibilityRecords: [ParsedAccessibility]
  let shaderUniformNames: [Int: Set<String>]
  let conditionalTraces: [NativeSwiftConditionalTraceSnapshot]
  let impulses: [ParsedImpulse]
  /// `WAKE_IN` requests, as the words the document wrote.
  let wakeWords: [UInt32]
  let particleDefinitions: [ParsedParticleDefinition]
  /// `PARTICLE_LOOP` and `PARTICLE_COMPARE`, in wire order: each frame runs them in that order,
  /// and a comparison sees the state the loops before it left.
  let particleOperations: [ParsedParticleOperation]
  var hasParticleLoop: Bool {
    particleOperations.contains {
      if case .loop = $0 { true } else { false }
    }
  }
  /// `EVENT_ACTION` handlers in wire order, which is the order a dispatched event visits them.
  let eventHandlers: [ParsedEventHandler]
  /// `RUN_ACTION` bodies in wire order; see `ParsedRunAction`.
  let runActions: [ParsedRunAction]
  /// `FloatFunctionDefine`s by id, a later definition of an id replacing an earlier one as the
  /// reference's object table does.
  let functions: [Int: ParsedFunction]
  let needsContinuousFrames: Bool
  /// Whether any component carries a marquee. It does not by itself ask for frames — only a host's
  /// measurement knows whether the content overflows — but its offset reads the clock, so a frame
  /// can never be served from the static snapshot cache.
  let hasMarquee: Bool
  /// See `NativeSwiftDocumentSnapshot.needsWallClockRefresh`.
  let needsWallClockRefresh: Bool
  let linkedOperationCount: Int
  /// The opcodes of every operation on the wire, once each, header excluded.
  let operationCensus: [Int]

  // Per-document facts the frame resolver would otherwise recompute on every frame. They depend
  // only on what was decoded, so the decoder settles them once.

  /// `images` as snapshots in id order, shared by every frame's snapshot.
  let imageSnapshots: [NativeSwiftImageResourceSnapshot]
  /// The components `componentValues` bind, and the scrolls whose published extents the document
  /// reads, as `NativeSwiftDocumentSnapshot.boundComponents`.
  let boundComponentIDs: Set<Int>
  /// The components `componentValues` bind, as `NativeSwiftDocumentSnapshot.sizeBoundComponents`.
  let sizeBoundComponentIDs: Set<Int>
  /// The scrolls in `boundComponentIDs`, as `NativeSwiftDocumentSnapshot.measuredScrolls`.
  let measuredScrollIDs: Set<Int>
  /// The scrolls whose layout loads a maximum or content length, in document order, so a later
  /// one wins a variable two name. Only those the document reads are in `boundComponentIDs`.
  let scrollsWithExtents: [ParsedNode]
  /// Whether a float expression reads a number it or a later step writes, so the first resolution
  /// may fail until the steps rerun (see `resolveFrame`).
  let floatExpressionsReadForward: Bool
  /// Whether a step reads an id it or a later step writes last, so a walk can move a value with
  /// no input moved.
  let readsALaterWrite: Bool
  /// The positions of the steps reading a ComponentValue, directly or through steps, in wire order.
  let componentValueReaders: [Int]
  /// Whether an animated float's target reads a ComponentValue: a frame then walks at the sizes
  /// before the layout's, and again at the layout's, which retargets the animation as AndroidX's
  /// goldens draw it.
  let componentValuesRetargetAnAnimation: Bool
  /// How many `PaintData` and draw steps `resolutionSteps` holds.
  let paintDataStepCount: Int
  let drawStepCount: Int
  /// Whether a layout word reads a component-value output, so writing one invalidates subtree
  /// estimates (see `publishComponentValues`).
  let layoutReadsComponentValues: Bool
  /// What `paintCommands` reruns and repaints when a component shows another size.
  let componentPaintPlan: ParsedComponentPaintPlan
  /// Whether the document draws at its top level, with no root layout.
  let drawsAtRoot: Bool
}

struct ParsedDynamicFloatList {
  let lengthWord: UInt32
  var updates: [(index: UInt32, value: UInt32)]
}

struct ParsedImageResource {
  let id: Int
  let width: Int
  let height: Int
  let type: Int
  let encoding: Int
  let data: Data

  /// Whether this is a component offscreen buffer rather than an image: it has no pixels to
  /// decode, so it is not exported as an image resource.
  var isComponentOffscreenBuffer: Bool {
    encoding == NativeSwiftBitmapEncoding.componentOffscreenBuffer
  }

  var snapshot: NativeSwiftImageResourceSnapshot {
    NativeSwiftImageResourceSnapshot(
      id: id, width: width, height: height, type: type, encoding: encoding, data: data)
  }
}

struct ParsedComponentValue {
  let type: Int
  let componentID: Int
  let valueID: Int
}

/// `ATTRIBUTE_TIME`: which clock field an attribute publishes, and from what instant.
struct ParsedTimeAttribute {
  let outputID: Int
  /// A `LongConstant` holding epoch milliseconds, or an id naming none, which means now.
  let timeID: Int
  /// The low byte of the wire's short, which is all the reference executes on.
  let type: Int
  let argumentIDs: [Int]
}

struct ParsedColorAttribute {
  let outputID: Int
  let colorID: Int
  let type: Int
}

struct ParsedColorExpression {
  let outputID: Int
  let modeAndAlpha: Int
  let first: Int
  let second: Int
  let third: Int

  /// The low byte of `modeAndAlpha`, which holds the mode (AndroidX eea249910d72
  /// ColorExpression.java:167).
  private static let modeMask = 0xff

  /// The `NativeSwiftColorExpressionMode` this expression computes its colour with.
  var mode: Int { modeAndAlpha & Self.modeMask }

  /// The unsigned upper half of `modeAndAlpha`: the alpha byte, fixed-point alpha or alpha float id.
  /// The word is signed on the wire, so an id of 0x8000 or more makes it negative; masking keeps
  /// that id rather than a sign-extended negative value.
  var alphaField: UInt32 { UInt32(truncatingIfNeeded: modeAndAlpha >> 16) & 0xffff }

  /// The float words this expression reads, which depend on its mode.
  ///
  /// Modes 0...3 blend two **colours**: their first two fields are literal ARGB or colour ids, not
  /// float references, and only the third is the tween. Reading all three as references makes a
  /// static document look like it reads a clock — `0xff800001` as ARGB has the bit pattern of a
  /// NaN-boxed reference to `CONTINUOUS_SEC`, and `0xff800002` to `TIME_IN_SEC` — and the host then
  /// keeps a display link or a one-second wakeup alive for a document that never changes.
  /// Modes 4...6 build a colour from float channels, so all three are words, and mode 6 carries its
  /// alpha as a reference in the high half of `modeAndAlpha`.
  var floatWords: [UInt32] {
    func word(_ value: Int) -> UInt32 { UInt32(bitPattern: Int32(truncatingIfNeeded: value)) }
    switch mode {
    case NativeSwiftColorExpressionMode
      .colorColorInterpolate...NativeSwiftColorExpressionMode.idIDInterpolate:
      return [word(third)]
    case NativeSwiftColorExpressionMode.hsv, NativeSwiftColorExpressionMode.argb:
      return [word(first), word(second), word(third)]
    case NativeSwiftColorExpressionMode.idARGB:
      return [word(first), word(second), word(third), alphaReferenceWord]
    default:
      return []
    }
  }

  /// `ID_ARGB`'s alpha: the float id the mode word's high half names, as a reference word.
  var alphaReferenceWord: UInt32 {
    NativeSwiftFloatExpression.referenceWord(alphaField)
  }
}

struct ParsedNamedVariable: Sendable {
  let id: Int
  let type: Int
}

struct ParsedDataMapLookup {
  let outputID: Int
  let mapID: Int
  let keyTextID: Int
  /// The `DATA_MAP_LOOKUP` operation's byte offset, for resolution failures.
  let offset: Int
}

struct ParsedNamedAction {
  let nameTextID: Int
  let valueType: Int
  let valueID: Int
}

enum ParsedAction {
  case named(ParsedNamedAction)
  case integerExpression(targetID: Int, expressionID: Int)
  case floatExpression(targetID: Int, expressionID: Int)
  case integerValue(targetID: Int, value: Int)
  /// `VALUE_FLOAT_CHANGE_ACTION`: set a float to a (possibly computed) value.
  case floatValue(targetID: Int, value: UInt32)
  /// `VALUE_STRING_CHANGE_ACTION`: set a text to another text's value.
  case textValue(targetID: Int, textID: Int)
  case hostAction(id: Int)
  case hostMetadataAction(id: Int, textID: Int)
  case haptic(type: Int)
  case playSound(id: Int)
}

extension ParsedAction {
  /// The value id running this action writes, and whether a number; nil for an effect.
  var output: (valueID: Int, isNumeric: Bool)? {
    switch self {
    case .integerExpression(let targetID, _), .floatExpression(let targetID, _),
      .integerValue(let targetID, _), .floatValue(let targetID, _):
      (targetID, true)
    case .textValue(let targetID, _): (targetID, false)
    case .named, .hostAction, .hostMetadataAction, .haptic, .playSound: nil
    }
  }

  /// A visitor over the value ids running this action reads. An expression action declared in
  /// `floatExpressions` or `integerExpressions` evaluates the expression's operands where it runs;
  /// one not declared there reads the value at the expression's id.
  func forEachInputID(
    floatExpressions: [Int: ParsedFloatExpression] = [:],
    integerExpressions: [Int: ParsedIntegerExpression] = [:], _ body: (Int) -> Void
  ) {
    switch self {
    case .floatValue(_, let valueWord):
      if let inputID = NativeSwiftFloatExpression.referenceID(valueWord) { body(inputID) }
    case .named(let action): body(action.valueID)
    case .textValue(_, let textID): body(textID)
    case .floatExpression(_, let expressionID):
      guard let expression = floatExpressions[expressionID] else { return body(expressionID) }

      for operandID in expression.words.lazy.compactMap(NativeSwiftFloatExpression.referenceID) {
        body(operandID)
      }
    case .integerExpression(_, let expressionID):
      guard let expression = integerExpressions[expressionID] else { return body(expressionID) }

      _ = NativeSwiftIntegerExpression.references(
        where: {
          body($0)
          return false
        }, mask: expression.mask, tokens: expression.tokens)
    case .integerValue, .hostAction, .hostMetadataAction, .haptic, .playSound: break
    }
  }

  /// Whether the action reaches the host (an action, a haptic, a sound) instead of writing a
  /// value.
  var isEffect: Bool {
    switch self {
    case .hostAction, .hostMetadataAction, .haptic, .playSound, .named: true
    case .integerExpression, .floatExpression, .integerValue, .floatValue, .textValue: false
    }
  }

  /// Whether running this action reads a variable `isTarget` accepts.
  func reads(where isTarget: (Int) -> Bool) -> Bool {
    var readsATarget = false
    forEachInputID { readsATarget = readsATarget || isTarget($0) }
    return readsATarget
  }
}

enum ParsedSound {
  case data(Data)
  case expression([UInt32])
}

struct ParsedClickArea {
  let id: Int
  let contentDescriptionID: Int
  let left: UInt32
  let top: UInt32
  let right: UInt32
  let bottom: UInt32
  let metadataID: Int
}

struct ParsedModifierContainer {
  let node: ParsedNode?
  let gesture: NativeSwiftGestureKind?
  /// Set when the container is an `EVENT_ACTION` or `RUN_ACTION` body, which collects the action
  /// operations inside it for itself rather than for a component's gesture.
  var actionSink: ParsedActionSink?
  /// Set when the container is a `FloatFunctionDefine` body, whose end completes the function.
  var isFunctionBody = false
  /// Set when the container is a scroll modifier: the component its touch expression scrolls.
  var scrollOwner: ParsedNode?
}

/// AndroidX `FloatFunctionDefine`: a body of operations that runs only when called, with its
/// argument ids loaded first. This player calls one as a custom visibility animation
/// (`AnimationSpec`'s enter and exit function ids); `FunctionCall` is not migrated.
///
/// The body's float expressions are its own: they read the arguments, which hold nothing until a
/// call loads them, so they are evaluated per call rather than with the document's frame. Its
/// drawing is kept as commands to resolve against those values. The body starts from a reset
/// paint, as the reference resets it before running the function.
struct ParsedFunction {
  let id: Int
  let argumentIDs: [Int]
  let expressions: [ParsedFloatExpression]
  /// For each of `expressions`, how many of `commands` precede it in the body. A body may set the
  /// same id between draws, so each expression runs just before the first command after it.
  let expressionPositions: [Int]
  let commands: [ParsedDrawCommand]
  /// The `FUNCTION_DEFINE` operation's byte offset, for evaluation failures.
  let offset: Int
}

/// A document-level container that owns the action operations read inside it, by its index in
/// `ParsedDocument.eventHandlers` or `ParsedDocument.runActions`.
enum ParsedActionSink {
  case eventHandler(Int)
  case runAction(Int)
}

/// AndroidX's `EventActionOperation`: a handler for host-dispatched events of one type. An event
/// whose metadata equals `filter` writes its data into `dataIDs` (a zero id skips that slot), then,
/// when `condition` is absent or evaluates non-zero, runs `actions` and reports `flags`.
struct ParsedEventHandler {
  let type: Int
  let filter: Int
  let flags: Int
  let dataIDs: [Int]
  let condition: [UInt32]?
  var actions: [ParsedAction] = []
  /// The `EVENT_ACTION` operation's byte offset, for evaluation failures.
  let offset: Int
}

/// AndroidX's `RunActionOperation`: actions run each time the document is painted, rather than on
/// a gesture. The reference runs them only once a component has been painted, and never runs a
/// host action from one (`Limits.ENABLE_RUN_ACTION_HOST_ACTIONS` is off), so a host action read
/// inside is dropped rather than stored.
struct ParsedRunAction {
  /// Whether a component was open, or had already been read, when the operation was: the
  /// reference's `mLastComponent` is null until one has, and the body is then inert.
  let followsComponent: Bool
  var actions: [ParsedAction] = []
}

struct ParsedAccessibility {
  let contentDescriptionID: Int
  let role: Int
  let textID: Int
  let stateDescriptionID: Int
  let mode: Int
  let isEnabled: Bool
  let isClickable: Bool
}

/// `IMPULSE_START`'s two words, and which of its `IMPULSE_PROCESS` containers is the process
/// body: AndroidX runs the last child as the body when it is one, and everything else once, on the
/// first frame inside the window.
struct ParsedImpulse {
  let durationWord: UInt32
  let startAtWord: UInt32
  var processSegment: Int?
}

/// Where a draw command sits in an impulse: its setup (`segment` -1) or its n-th process container.
struct ParsedImpulseGate {
  let impulse: Int
  let segment: Int
}

struct ParsedFrameEffect {
  let action: ParsedAction
  let impulseGate: ParsedImpulseGate?
}

/// AndroidX `ImpulseOperation`'s phase at one frame.
enum NativeSwiftImpulsePhase {
  case waiting, initialize, process, idle
}

struct ParsedDrawCommand {
  /// Set when the command is drawn by an impulse, which shows it only in the matching phase.
  var impulseGate: ParsedImpulseGate?
  /// Whether a geometry word reads a component-value binding of the component that draws it, a size
  /// a host may lay out only after the draw resolved. The bindings are only all known once
  /// the whole document has decoded, so the decoder settles it then with
  /// `markComponentGeometry(_:)` rather than every frame rebuilding the set and the word list.
  private(set) var usesComponentGeometry = false
  /// The ordinal of its `ParsedResolutionStep.draw`, nil in a function body; set at decode end.
  var drawStepOrdinal: Int?
  /// The ordinal of the `PaintData` step whose paint it draws with; nil for the paint in place (a
  /// function body's, or the reset paint before any `PaintData`). Set at decode end.
  var paintDataOrdinal: Int?
  let kind: Int
  let words: [UInt32]
  /// Literal geometry never depends on a frame's expression table. Keeping the decoded floats
  /// here lets each immutable snapshot share the array's copy-on-write storage instead of mapping
  /// the same words again for every frame.
  let staticValues: [Float]?
  let paint: ParsedPaint
  let path: ParsedPath?
  let image: ParsedImageDraw?
  let alphaWord: UInt32?
  let textID: Int?
  let textStart: Int?
  let textEnd: Int?
  let textFlags: Int
  /// Word positions where the id-0 NaN is a "no value" sentinel rather than a reference, and so
  /// resolves to NaN: `DrawTextAnchored`'s `panY`, which the reference reads that way to leave the
  /// baseline where it is.
  let nanSentinelIndices: Set<Int>
  /// A `DrawToBitmap` redirect's target. Final at decode but for the component ids it names, which
  /// may be variables and are resolved with the frame's (or a function call's) values.
  let offscreenTarget: NativeSwiftOffscreenTargetSnapshot?
  /// `MATRIX_FROM_PATH`'s `NativeSwiftMatrixFromPathFlag` bits; zero for every other kind.
  let matrixFlags: Int

  init(
    kind: Int, words: [UInt32], paint: ParsedPaint, path: ParsedPath? = nil,
    image: ParsedImageDraw? = nil, alphaWord: UInt32? = nil, textID: Int? = nil,
    textStart: Int? = nil, textEnd: Int? = nil, textFlags: Int = 0,
    nanSentinelIndices: Set<Int> = [], offscreenTarget: NativeSwiftOffscreenTargetSnapshot? = nil,
    matrixFlags: Int = 0
  ) {
    self.kind = kind
    self.words = words
    self.nanSentinelIndices = nanSentinelIndices.filter {
      words.indices.contains($0) && NativeSwiftFloatExpression.referenceID(words[$0]) == 0
    }
    staticValues =
      words.contains { NativeSwiftFloatExpression.referenceID($0) != nil }
      ? nil : words.map(Float.init(bitPattern:))
    self.paint = paint
    self.path = path
    self.image = image
    self.alphaWord = alphaWord
    self.textID = textID
    self.textStart = textStart
    self.textEnd = textEnd
    self.textFlags = textFlags
    self.offscreenTarget = offscreenTarget
    self.matrixFlags = matrixFlags
  }

  /// Decides `usesComponentGeometry` against the component-value output ids it may read. The words
  /// scanned are the command's own, its path's (command tokens included, as a flat scan), its
  /// image destination and its gradient coordinates.
  mutating func markComponentGeometry(_ componentValueIDs: Set<Int>) {
    func reads(_ words: [UInt32]) -> Bool {
      words.contains { word in
        NativeSwiftFloatExpression.referenceID(word).map(componentValueIDs.contains) ?? false
      }
    }
    usesComponentGeometry =
      reads(words) || reads(path?.words ?? []) || reads(image?.destination ?? [])
      || reads(paint.gradient?.coordinateWords ?? [])
      || (path?.sourceReferences(where: componentValueIDs.contains) ?? false)
  }

  /// The command with `values`, drawn with `fixedPaint` when a `PaintData` step fixed one.
  func resolve(
    values: [Int: Float], integers: [Int: Int], colors: [Int: UInt32], texts: [Int: String],
    matrices: [Int: ParsedMatrixExpression], fixedPaint: ParsedPaint? = nil
  ) throws
    -> NativeSwiftDrawCommandSnapshot
  {
    // Branches, not `fixedPaint ?? paint`, which copies the paint: 10% of a small canvas's paint.
    if let fixedPaint {
      return try resolve(
        values: values, integers: integers, colors: colors, texts: texts, matrices: matrices,
        drawnWith: fixedPaint)
    }
    return try resolve(
      values: values, integers: integers, colors: colors, texts: texts, matrices: matrices,
      drawnWith: paint)
  }

  private func resolve(
    values: [Int: Float], integers: [Int: Int], colors: [Int: UInt32], texts: [Int: String],
    matrices: [Int: ParsedMatrixExpression], drawnWith paint: ParsedPaint
  ) throws
    -> NativeSwiftDrawCommandSnapshot
  {
    // An unwritten document variable is NaN on the circle, as Kotlin's `RcPlayerState.resolve`
    // leaves it, so the circle draws nothing rather than round the origin.
    let unwrittenDocumentVariable: Float = kind == NativeSwiftDrawKind.textOnCircle ? .nan : 0
    let resolvedValues =
      staticValues
      ?? words.indices.map { index in
        nanSentinelIndices.contains(index)
          ? .nan
          : NativeSwiftFloatExpression.resolve(
            words[index], values: values, unwrittenDocumentVariable: unwrittenDocumentVariable)
      }
    let resolvedPath = try path?.resolve(values: values, integers: integers) ?? []
    let commandValues: [Float] =
      switch kind {
      // MATRIX_FROM_PATH draws as the matrix measured off its path, not as the path itself.
      case NativeSwiftDrawKind.matrixFromPath:
        NativeSwiftPathMeasure(resolvedPath).matrix(
          fraction: resolvedValues.first ?? 0, flags: matrixFlags)
      case NativeSwiftDrawKind.textOnCircle: NativeSwiftTextOnCircle.drawableValues(resolvedValues)
      default: resolvedValues
      }
    let isPathMatrix = kind == NativeSwiftDrawKind.matrixFromPath
    return NativeSwiftDrawCommandSnapshot(
      kind: kind,
      values: commandValues,
      colorARGB: try resolvePaintColor(paint, colors: colors),
      alpha: alphaWord.map { NativeSwiftFloatExpression.resolve($0, values: values) }
        ?? min(max(NativeSwiftFloatExpression.resolve(paint.alpha, values: values), 0), 1),
      strokeWidth: NativeSwiftFloatExpression.resolve(paint.strokeWidth, values: values),
      isStroke: paint.isStroke,
      strokeCap: paint.strokeCap,
      strokeJoin: paint.strokeJoin,
      blendMode: paint.blendMode,
      path: isPathMatrix ? [] : resolvedPath,
      pathWinding: path?.winding(integers: integers) ?? NativeSwiftPathWinding.nonZero,
      image: image?.resolve(values: values, texts: texts),
      textureImageID: paint.textureImageID,
      textureTileModeX: paint.textureTileModeX,
      textureTileModeY: paint.textureTileModeY,
      shaderMatrix: paint.fixedShaderMatrix
        ?? paint.shaderMatrixID.flatMap { matrices[$0] }.flatMap {
          NativeSwiftMatrixExpression.evaluate($0, values: values)
        },
      filterQuality: paint.filterQuality,
      usesComponentGeometry: usesComponentGeometry,
      gradient: paint.gradient.map { gradient in
        NativeSwiftGradientSnapshot(
          kind: gradient.kind,
          // A colour word is a literal ARGB unless its bit is set in the register, where it is an
          // ID resolved from the same colour table every other paint colour comes from.
          colorsARGB: gradient.colorWords.enumerated().map { index, word in
            if index < ParsedGradient.maximumColorIDs, gradient.colorRegister & (1 << index) != 0 {
              return colors[word] ?? 0
            }
            return UInt32(bitPattern: Int32(word))
          },
          stops: gradient.stopWords.map { NativeSwiftFloatExpression.resolve($0, values: values) },
          values: gradient.coordinateWords.map {
            NativeSwiftFloatExpression.resolve($0, values: values)
          },
          tileMode: gradient.tileMode)
      },
      text: textID.flatMap { id in
        guard let text = texts[id], let start = textStart, let end = textEnd else {
          return texts[id]
        }
        // DrawTextRun offsets are UTF-16 code units, as in Android's String. As in the AndroidX
        // player, an end of -1 or past the text runs to its end; every other bound is clamped so
        // a malformed run selects an empty or shorter slice instead of trapping.
        let units = Array(text.utf16)
        let lower = min(max(start, 0), units.count)
        let upper =
          end == nativeSwiftDrawTextRunEndOfText || end > units.count
          ? units.count : max(end, lower)
        return String(decoding: units[lower..<upper], as: UTF16.self)
      }, textSize: NativeSwiftFloatExpression.resolve(paint.textSize, values: values),
      textFlags: textFlags,
      unsetValueIndices: nanSentinelIndices.sorted(),
      offscreenTarget: offscreenTarget?.resolvingComponents(values: values, integers: integers))
  }

  private func resolvePaintColor(_ paint: ParsedPaint, colors: [Int: UInt32]) throws -> UInt32 {
    let destination = paint.colorID.flatMap { colors[$0] } ?? paint.colorARGB
    guard let mode = paint.colorFilterMode else { return destination }
    // These commands carry paint state but do not draw it. Validate when a later command
    // consumes the filter, allowing a document to clear it before an image/shader draw.
    switch kind {
    case NativeSwiftDrawKind.matrixSave, NativeSwiftDrawKind.matrixRestore,
      NativeSwiftDrawKind.matrixTranslate, NativeSwiftDrawKind.matrixScale,
      NativeSwiftDrawKind.matrixRotate, NativeSwiftDrawKind.matrixSkew,
      NativeSwiftDrawKind.matrixFromPath, NativeSwiftDrawKind.clipRect,
      NativeSwiftDrawKind.clipPath, NativeSwiftDrawKind.drawToBitmap:
      return destination
    default: break
    }
    let solidPrimitive: Bool
    switch kind {
    case NativeSwiftDrawKind.rect, NativeSwiftDrawKind.oval, NativeSwiftDrawKind.circle,
      NativeSwiftDrawKind.line, NativeSwiftDrawKind.roundRect, NativeSwiftDrawKind.arc,
      NativeSwiftDrawKind.sector, NativeSwiftDrawKind.path, NativeSwiftDrawKind.tweenPath:
      solidPrimitive = true
    default: solidPrimitive = false
    }
    guard mode == .sourceIn, solidPrimitive, image == nil,
      paint.gradient == nil, paint.textureImageID == nil
    else {
      throw NativeSwiftCoreError.unsupported(
        opcode: NativeSwiftWireOpcode.paintValues, offset: paint.colorFilterOffset,
        reason: "Color filters support only SRC_IN on solid primitives (draw kind \(kind))")
    }
    let source = paint.colorFilterID.flatMap { colors[$0] } ?? paint.colorFilterARGB ?? destination
    // SRC_IN keeps source RGB and multiplies source and destination alpha. Paint alpha is
    // separate snapshot state and is applied once by the renderer, after the color filter.
    let alpha = ((source >> 24) * (destination >> 24) + 127) / 255
    return (source & 0x00ff_ffff) | (alpha << 24)
  }
}

struct ParsedImageDraw {
  let imageID: Int
  let source: [UInt32]
  let destination: [UInt32]
  let scaleType: Int
  let scaleFactor: UInt32
  let contentDescriptionID: Int
  /// Set for a `DrawBitmap` of a component offscreen buffer: the source is the whole buffer at the
  /// size it was last drawn at, not the placeholder size it was declared with.
  var sourceIsWholeBitmap = false

  func resolve(values: [Int: Float], texts: [Int: String]) -> NativeSwiftImageDrawSnapshot {
    let source = source.map { NativeSwiftFloatExpression.resolve($0, values: values) }
    let destination = destination.map { NativeSwiftFloatExpression.resolve($0, values: values) }
    return NativeSwiftImageDrawSnapshot(
      imageID: imageID,
      sourceLeft: source[0], sourceTop: source[1], sourceRight: source[2],
      sourceBottom: source[3], destinationLeft: destination[0], destinationTop: destination[1],
      destinationRight: destination[2], destinationBottom: destination[3], scaleType: scaleType,
      scaleFactor: NativeSwiftFloatExpression.resolve(scaleFactor, values: values),
      contentDescription: contentDescriptionID == 0 ? nil : texts[contentDescriptionID],
      sourceIsWholeBitmap: sourceIsWholeBitmap)
  }
}

/// The word for a literal `-1`, which is how a node says "no maximum". Spelled once so the default
/// cannot drift from the `> 1_000_000 ? -1` sentinel the snapshot still hands the layout.
let nativeSwiftNegativeOneWord = Float(-1).bitPattern

/// Padding held as it arrived on the wire. `NativeSwiftInsets` stays the resolved, public shape.
struct ParsedInsetWords {
  var left: UInt32 = 0
  var top: UInt32 = 0
  var right: UInt32 = 0
  var bottom: UInt32 = 0
}

// `ParsedNode` itself is declared in NativeSwiftDocumentDecoder.swift, beside the only code that
// may build it; see the ownership note there. What reads a node lives here.
extension ParsedNode {
  /// Whether any word in this subtree reads a variable `isTarget` accepts.
  ///
  /// A player that publishes a value the document reads has to refresh it: a frame that resolves a
  /// calendar field once and then idles shows a frozen clock. This is the scan that decides it, and
  /// it covers every word a node can carry — geometry, padding, spacing, corner radii, text, and
  /// each draw command's own words, path, gradient and image fields. Without
  /// `countingScrollExtents` it skips a scroll's maximum and content length, which layout writes;
  /// `includingReadsWhenRun` adds what the node's actions read when a tap runs them.
  func references(
    where isTarget: (Int) -> Bool, includingReadsWhenRun: Bool = false,
    countingScrollExtents: Bool = true
  ) -> Bool {
    func matches(_ word: UInt32) -> Bool {
      NativeSwiftFloatExpression.referenceID(word).map(isTarget) ?? false
    }
    if matches(widthWord) || matches(heightWord) || matches(spacingWord)
      || matches(borderWidthWord)
    {
      return true
    }
    if matches(paddingWords.left) || matches(paddingWords.top) || matches(paddingWords.right)
      || matches(paddingWords.bottom)
    {
      return true
    }
    if matches(minimumWidthWord) || matches(maximumWidthWord) || matches(minimumHeightWord)
      || matches(maximumHeightWord)
    {
      return true
    }
    if cornerRadiusWords.contains(where: matches) { return true }
    if let offsetXWord, matches(offsetXWord) { return true }
    if let offsetYWord, matches(offsetYWord) { return true }
    if let zIndexWord, matches(zIndexWord) { return true }
    if let visibilityID, isTarget(visibilityID) { return true }
    if let stateIndexID, isTarget(stateIndexID) { return true }
    if let scrollPositionWord, matches(scrollPositionWord) { return true }
    if countingScrollExtents, let scrollMaximumWord, matches(scrollMaximumWord) { return true }
    if countingScrollExtents, let scrollNotchMaxID, isTarget(scrollNotchMaxID) {
      return true
    }
    if matches(marqueeRepeatDelayWord) || matches(marqueeInitialDelayWord)
      || matches(marqueeSpacingWord)
    {
      return true
    }
    if let marqueeVelocityWord, matches(marqueeVelocityWord) { return true }
    if includingReadsWhenRun,
      actions.values.joined().contains(where: { $0.reads(where: isTarget) })
    {
      return true
    }
    if let collapsiblePriorityWord, matches(collapsiblePriorityWord) { return true }
    if let text,
      matches(text.sizeWord) || matches(text.weightWord)
        || text.fontSettingValueWords.contains(where: matches)
        || (text.autosize?.minimumWord.map(matches) ?? false)
        || (text.autosize?.maximumWord.map(matches) ?? false)
    {
      return true
    }
    if let custom,
      custom.properties.contains(where: { property in
        switch property.dataType {
        case NativeSwiftCustomPropertyType.floatProperty, NativeSwiftCustomPropertyType.floatReturn:
          return matches(UInt32(bitPattern: Int32(truncatingIfNeeded: property.valueBits)))
        case NativeSwiftCustomPropertyType.intIDProperty, NativeSwiftCustomPropertyType.intReturn:
          return isTarget(property.valueBits)
        default:
          return false
        }
      })
    {
      return true
    }
    // A layout computation reads its values each time the component is laid out, so one that
    // reads the clock moves the layout with it.
    let computeReads = layoutComputes.contains { compute in
      compute.steps.contains { $0.referencedIDs.contains(where: isTarget) }
    }
    if computeReads { return true }
    for command in commands {
      if command.words.contains(where: matches) { return true }
      if let path = command.path, path.references(where: isTarget) { return true }
      if let gradient = command.paint.gradient {
        if gradient.coordinateWords.contains(where: matches) { return true }
        if gradient.stopWords.contains(where: matches) { return true }
      }
      if let image = command.image {
        if image.source.contains(where: matches) || image.destination.contains(where: matches) {
          return true
        }
        if matches(image.scaleFactor) { return true }
      }
      if matches(command.paint.strokeWidth) { return true }
      if matches(command.paint.alpha) { return true }
      if matches(command.paint.textSize) { return true }
      if let alphaWord = command.alphaWord, matches(alphaWord) { return true }
    }
    return children.contains {
      $0.references(
        where: isTarget, includingReadsWhenRun: includingReadsWhenRun,
        countingScrollExtents: countingScrollExtents)
    }
  }
}

struct ParsedCustom {
  let configID: Int
  let properties: [ParsedCustomProperty]
  /// The `LAYOUT_CUSTOM` operation's byte offset, for resolution failures.
  let offset: Int
}

struct ParsedCustomProperty {
  let type: Int
  let dataType: Int
  let valueBits: Int
}
