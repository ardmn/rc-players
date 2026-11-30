import Foundation
import Testing

@testable import RcNativePlayerCore

/// The values AndroidX and the Kotlin player give a host's edge values, each with its source, so a
/// test's expected value reads as the rule it checks.
enum HostValueSpec {
  /// A reset Android paint's text size, Skia's `SkPaintDefaults_TextSize` (SkPaintDefaults.h:20).
  static let skiaDefaultTextSize: Float = 12
  /// The text size a canvas paint holds until the document sets one: Kotlin's
  /// `RcPaintState.textSize`.
  static let paintDefaultTextSize: Float = 16
  /// The largest text size the players lay out: Kotlin's `RC_MAX_TEXT_SIZE_PX`.
  static let largestTextSize: Float = 1_000_000
  /// `CoreText`'s autosize bounds when the document sets none (CoreText.java:720-721).
  static let autosizeDefaultMinimum: Float = 4
  static let autosizeDefaultMaximum: Float = 400
  /// `FontWeight.Normal`, which Kotlin's `rcFontWeight` gives a NaN weight.
  static let normalWeight: Float = 400
  /// The weights Compose's `FontWeight` accepts.
  static let lightestWeight: Float = 1
  static let heaviestWeight: Float = 1_000
  /// The loop operations AndroidX runs in one frame, `MAX_OP_COUNT` (Limits.java:24).
  static let loopOperationBudget = 20_000
  /// The ids `RemoteComposeStateTest.testBoundsChecking` writes: the first past
  /// `Limits.MAX_STATE_DATA` (Limits.java:39 at 66ea9cc4), and -1.
  static let idsOutsideStateData = [NativeSwiftStateData.maxStateData, -1]
}

/// Documents with one host-written variable feeding one consumer, built in code where the
/// `Fixtures/host-value-edges` files have no variant for the rule under test.
enum HostValueEdgeDocuments {
  typealias Op = NativeSwiftWireOpcode

  /// Each document's side: room for its one component, otherwise arbitrary.
  static let documentSide = 100
  /// The host float's id in every document here: clear of the component and text ids.
  static let hostFloatID = 40
  /// The host float's value until a host writes it.
  static let hostFloatDefault: Float = 1
  static let opaqueBlackARGB: UInt32 = 0xff00_0000
  /// The component id of the one component a test looks up.
  static let componentID = 3
  static let textID = 5
  /// The size a document's text draws at when its size is not under test: any size Android takes
  /// as it is.
  static let ordinaryTextSize: Float = 16

  /// A literal `DrawRect` of the unit square: any shape works, tests count the draws.
  static func drawUnitSquare(_ writer: Writer) {
    writer.u8(Op.drawRect).float(0).float(0).float(1).float(1)
  }

  /// A new document declaring the host float `HostValueEdgeFixtures.floatName` at `hostFloatID`.
  static func documentWithHostFloat(default value: Float = hostFloatDefault) -> Writer {
    let writer = Writer()
    writer.header(width: documentSide, height: documentSide)
    writer.declareFloat(id: hostFloatID, value: value, name: HostValueEdgeFixtures.floatName)
    return writer
  }

  /// A document declaring only the host variable `name`, of `type`, at `id`: no value of its own,
  /// and an empty root.
  static func namedOnly(id: Int, type: Int, name: String) -> Data {
    let writer = Writer()
    writer.header(width: documentSide, height: documentSide)
    writer.namedVariable(id: id, type: type, name: name)
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.containerEnd)
    return writer.data
  }

  // MARK: - Marquee

  enum Marquee {
    /// A velocity in pixels per second that sweeps `overflow` in 200 / 30 = 6.7 s.
    static let velocity: Float = 30
    /// The distance the text overflows its box: any positive value.
    static let overflow: Float = 200
    /// Text narrower than its box by this much: any negative overflow.
    static let negativeOverflow: Float = -50
    static let density: Float = 1
    /// Inside the first sweep, where a moving marquee's offset is not 0.
    static let midSweepSeconds: TimeInterval = 2.5
    /// Repeats of an 8-character word: wider than the document, so the text overflows.
    static let textRepeats = 40
    /// AndroidX's iteration count for a marquee that never stops.
    static let repeatForever = -1
    static let linearMode = 0

    /// A long text whose marquee velocity is the host float.
    static func document() -> Data {
      let writer = documentWithHostFloat(default: velocity)
      writer.text(id: textID, String(repeating: "scrolls ", count: textRepeats))
      writer.u8(Op.layoutRoot).int(1)
      writer.openTextLayout(
        id: componentID, textID: textID, colorARGB: opaqueBlackARGB,
        sizeWord: Writer.literal(ordinaryTextSize),
        weightWord: Writer.literal(HostValueSpec.normalWeight))
      writer.u8(Op.modifierMarquee).int(repeatForever).int(linearMode)
        .float(0).float(0).float(0).int(Writer.nanReference(hostFloatID))
      writer.u8(Op.containerEnd).u8(Op.containerEnd)
      return writer.data
    }

    /// A marquee snapshot built directly, with no delays or spacing.
    static func snapshot(velocity: Float) -> NativeSwiftMarqueeSnapshot {
      NativeSwiftMarqueeSnapshot(
        iterations: repeatForever, animationMode: linearMode, repeatDelayMillis: 0,
        initialDelayMillis: 0, spacing: 0, velocity: velocity)
    }
  }

  // MARK: - Computed floats

  /// The host float is the input; float `outputID`, named `outputName`, is input + 0.
  enum CopiedByExpression {
    static let outputID = 70
    static let outputName = "USER:sum"
    /// Not 1, so a stale output and a fresh one differ.
    static let inputDefault: Float = 5

    static func document() -> Data {
      let writer = documentWithHostFloat(default: inputDefault)
      writer.declareFloat(id: outputID, value: 0, name: outputName)
      let addZero = [
        Writer.nanReference(hostFloatID), Writer.literal(0),
        Writer.floatOperator(NativeSwiftFloatOperator.add),
      ]
      writer.floatExpression(id: outputID, words: addZero)
      writer.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
      return writer.data
    }
  }

  /// The host string `HostValueEdgeFixtures.textName`, and float `lengthID` (named `lengthName`),
  /// which a `TextLength` sets to the string's length.
  enum TextLengthOfHostText {
    static let lengthID = 80
    static let lengthName = "USER:length"
    static let initialText = "hello"

    static func document() -> Data {
      let writer = Writer()
      writer.header(width: documentSide, height: documentSide)
      writer.text(id: textID, initialText)
      writer.namedVariable(
        id: textID, type: NativeSwiftNamedVariableType.string, name: HostValueEdgeFixtures.textName)
      writer.declareFloat(id: lengthID, value: 0, name: lengthName)
      writer.u8(Op.textLength).int(lengthID).int(textID)
      writer.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
      return writer.data
    }
  }

  /// A float `DataMapLookup` into `outputID` (named `outputName`): the key text `lookupKey` looks
  /// up `lookedUpValue`.
  enum FloatFromDataMap {
    static let mapID = 70
    static let valueID = 71
    static let outputID = 73
    static let outputName = "USER:looked-up"
    static let lookupKey = "key"
    static let lookedUpValue: Float = 2.75

    static func document() -> Data {
      let writer = Writer()
      writer.header(width: documentSide, height: documentSide)
      writer.text(id: textID, lookupKey)
      writer.u8(Op.dataFloat).int(valueID).float(lookedUpValue)
      let keyBytes = Array(lookupKey.utf8)
      let entryCount = 1
      writer.u8(Op.idMap).int(mapID).int(entryCount).int(keyBytes.count).raw(Data(keyBytes))
        .u8(NativeSwiftDataMapType.float).int(valueID)
      writer.declareFloat(id: outputID, value: 0, name: outputName)
      writer.u8(Op.dataMapLookup).int(outputID).int(mapID).int(textID)
      writer.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
      return writer.data
    }
  }

  // MARK: - Text

  /// A `CoreText` autosizing between the floats named `minimumName` and `maximumName`.
  enum AutosizeBetweenHostBounds {
    static let minimumID = 70
    static let maximumID = 71
    static let minimumName = "USER:min"
    static let maximumName = "USER:max"

    static func document() -> Data {
      typealias Property = NativeSwiftTextProperty
      let writer = Writer()
      writer.header(width: documentSide, height: documentSide)
      writer.text(id: textID, "fit")
      writer.declareFloat(id: minimumID, value: hostFloatDefault, name: minimumName)
      writer.declareFloat(id: maximumID, value: hostFloatDefault, name: maximumName)
      writer.u8(Op.layoutRoot).int(1)
      let propertyCount = 3
      writer.u8(Op.coreText).int(textID).u16(propertyCount)
      writer.u8(Property.autosize).u8(1)
      writer.u8(Property.minFontSize).int(Writer.nanReference(minimumID))
      writer.u8(Property.maxFontSize).int(Writer.nanReference(maximumID))
      writer.u8(Op.containerEnd).u8(Op.containerEnd)
      return writer.data
    }
  }

  /// A `TextLayout` whose size is the host float.
  static func textSizedByHostFloat() -> Data {
    let writer = documentWithHostFloat()
    writer.text(id: textID, "hello")
    writer.u8(Op.layoutRoot).int(1)
    writer.textLayout(
      id: componentID, textID: textID, color: opaqueBlackARGB,
      sizeWord: Writer.nanReference(hostFloatID))
    writer.u8(Op.containerEnd)
    return writer.data
  }

  /// A `TextLayout` whose weight is the host float.
  static func textWeightedByHostFloat() -> Data {
    let writer = documentWithHostFloat(default: HostValueSpec.normalWeight)
    writer.text(id: textID, "hello")
    writer.u8(Op.layoutRoot).int(1)
    writer.openTextLayout(
      id: componentID, textID: textID, colorARGB: opaqueBlackARGB,
      sizeWord: Writer.literal(ordinaryTextSize),
      weightWord: Writer.nanReference(hostFloatID))
    writer.u8(Op.containerEnd).u8(Op.containerEnd)
    return writer.data
  }

  // MARK: - Layout

  /// A canvas under a `widthIn` or `heightIn` (`opcode`) from 0 to the host float.
  static func canvasUnderHostMaximum(_ opcode: Int) -> Data {
    let writer = documentWithHostFloat()
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.layoutContent).int(2)
    let noAnimation = -1
    writer.u8(Op.layoutCanvas).int(componentID).int(noAnimation)
    writer.u8(opcode).float(0).int(Writer.nanReference(hostFloatID))
    writer.u8(Op.canvasOperations)
    drawUnitSquare(writer)
    // Closes the canvas operations, the canvas, the content and the root.
    for _ in 0..<4 { writer.u8(Op.containerEnd) }
    return writer.data
  }

  // MARK: - Spring

  enum Spring {
    /// The float the spring computes, drawn as a rectangle's left edge.
    static let springID = 51
    /// A soft spring that settles over many frames, so a test sees it move.
    static let softStiffness: Float = 40
    static let softDamping: Float = 8
    /// The `remote-m3` selection spring, critically damped: damping = 2 * sqrt(stiffness).
    static let stiffStiffness: Float = 1_400
    static let stiffDamping: Float = 74.833_15
    /// The energy below which AndroidX stops the spring and snaps it to the target.
    static let stopThreshold: Float = 0.001
    /// About one 60 Hz frame.
    static let frameSeconds = 0.016

    /// Float `springID` springs towards the host float.
    static func document(
      initial: Float = hostFloatDefault, stiffness: Float = softStiffness,
      damping: Float = softDamping
    ) -> Data {
      let writer = documentWithHostFloat(default: initial)
      writer.spring(
        id: springID, towards: Writer.nanReference(hostFloatID), stiffness: stiffness,
        damping: damping, stopThreshold: stopThreshold)
      writer.u8(Op.drawRect).int(Writer.nanReference(springID)).float(0).float(1).float(1)
      return writer.data
    }
  }

  // MARK: - Loops

  enum Loop {
    /// What one unit-square pass costs AndroidX: the pass and its one body operation.
    static let operationsPerSquarePass = 2
    /// The passes the budget allows a loop drawing one unit square.
    static let cappedSquarePasses = HostValueSpec.loopOperationBudget / operationsPerSquarePass
    /// The float a loop with an index sets each pass.
    static let indexID = 70

    /// A loop of `squaresPerPass` unit squares a pass, then one square after it.
    static func squares(
      from: Float, step: Float, until: Float, squaresPerPass: Int = 1
    ) -> Data {
      let writer = Writer()
      writer.header(width: documentSide, height: documentSide)
      writer.loop(from: from, step: step, until: until) { body in
        for _ in 0..<squaresPerPass { drawUnitSquare(body) }
      }
      drawUnitSquare(writer)
      return writer.data
    }

    /// A loop setting `indexID` from 0 by `step` towards infinity, drawing a square a pass, then a
    /// square whose left edge is the index.
    static func indexedSquaresThenIndex(step: Float) -> Data {
      let writer = Writer()
      writer.header(width: documentSide, height: documentSide)
      writer.u8(Op.dataFloat).int(indexID).float(-1)
      writer.loop(indexID: indexID, from: 0, step: step, until: .infinity, body: drawUnitSquare)
      writer.u8(Op.drawRect).int(Writer.nanReference(indexID)).float(0).float(1).float(1)
      return writer.data
    }
  }
}

extension Writer {
  /// A `DataFloat` and the named variable a host writes it by.
  func declareFloat(id: Int, value: Float, name: String) {
    u8(NativeSwiftWireOpcode.dataFloat).int(id).float(value)
    namedVariable(id: id, type: NativeSwiftNamedVariableType.float, name: name)
  }

  /// An `AnimatedFloat` with no animation: float `id` is the expression `words`.
  func floatExpression(id: Int, words: [Int]) {
    u8(NativeSwiftWireOpcode.animatedFloat).int(id).int(words.count)
    for expressionWord in words { int(expressionWord) }
  }

  /// An `AnimatedFloat` that springs towards the float word `target`, with no boundary.
  func spring(id: Int, towards target: Int, stiffness: Float, damping: Float, stopThreshold: Float)
  {
    typealias Metadata = NativeSwiftFloatAnimationMetadata
    let expressionWords = 1
    let lengths =
      Metadata.springDescriptorWordCount << Metadata.parameterCountShift | expressionWords
    u8(NativeSwiftWireOpcode.animatedFloat).int(id).int(lengths).int(target)
      .float(Metadata.springMarker).float(stiffness).float(damping).float(stopThreshold)
      .int(NativeSwiftSpringBoundaryMode.none.rawValue)
  }

  /// A `LoopStart` of literal bounds whose body is `body`, closed. An `indexID` of 0 sets no index.
  func loop(
    indexID: Int = 0, from: Float, step: Float, until: Float, body: (Writer) -> Void
  ) {
    loop(
      indexID: indexID, fromWord: Writer.literal(from), stepWord: Writer.literal(step),
      untilWord: Writer.literal(until), body: body)
  }

  /// A `LoopStart` whose bounds are float words (a literal or a variable reference), closed.
  func loop(
    indexID: Int = 0, fromWord: Int, stepWord: Int, untilWord: Int, body: (Writer) -> Void
  ) {
    u8(NativeSwiftWireOpcode.loopStart).int(indexID).int(fromWord).int(stepWord).int(untilWord)
    body(self)
    u8(NativeSwiftWireOpcode.containerEnd)
  }

  /// A `TextLayout` left open for its modifiers: no animation, normal style, the default family,
  /// one line.
  func openTextLayout(id: Int, textID: Int, colorARGB: UInt32, sizeWord: Int, weightWord: Int) {
    let noAnimation = 0
    let normalStyle = 0
    let defaultFamily = -1
    let (alignment, overflow, maximumLines) = (1, 1, 1)
    u8(NativeSwiftWireOpcode.layoutText).int(id).int(noAnimation).int(textID)
      .int(Int(Int32(bitPattern: colorARGB))).int(sizeWord).int(normalStyle).int(weightWord)
      .int(defaultFamily).int(alignment).int(overflow).int(maximumLines)
  }
}

extension NativeSwiftNodeSnapshot {
  /// This node and every node below it.
  var subtree: [NativeSwiftNodeSnapshot] {
    var nodes: [NativeSwiftNodeSnapshot] = []
    var pending = [self]
    while let node = pending.popLast() {
      nodes.append(node)
      pending.append(contentsOf: node.children)
    }
    return nodes
  }

  /// The node in this subtree whose component id is `componentID`.
  func component(_ componentID: Int) -> NativeSwiftNodeSnapshot? {
    subtree.first { $0.componentID == componentID }
  }
}

extension NativeSwiftDocumentSession {
  /// Opens `data` and writes `value` to the float named `name`, recording a refusal and going on,
  /// so a test's other values are still checked.
  static func open(
    data: Data, writing value: Float, to name: String = HostValueEdgeFixtures.floatName
  ) throws -> NativeSwiftDocumentSession {
    let session = try open(data: data)
    #expect(session.setFloat(value, for: name), "\(name) refused \(value)")
    return session
  }
}

/// `Fixtures/host-value-edges`: one document per consumer, and `index.tsv` naming each with the
/// kind of value it takes.
enum HostValueEdgeFixtures {
  /// The names the Kotlin test declares, `RcHostValueEdgeRenderTest.FLOAT_NAME` and `TEXT_NAME`.
  static let floatName = "USER:v"
  static let textName = "USER:s"
  static let directory = "host-value-edges"
  /// The frames the Kotlin test renders, so an animation steps.
  static let frameCount = 5
  /// The time between those frames: about one 60 Hz frame.
  static let frameSeconds = 0.016

  /// The fixture names whose consumer takes a value of `kind` ("float" or "text").
  static func names(kind: String) throws -> [String] {
    let index = try String(
      decoding: NativeTestFixtures.data("\(directory)/index.tsv"), as: UTF8.self)
    let rows = index.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
    return rows.filter { $0.count == 2 && $0[1] == kind }.map { $0[0] }
  }

  static func document(_ name: String) throws -> Data {
    try NativeTestFixtures.data("\(directory)/\(name).rc")
  }

  /// Snapshots `frameCount` frames, recording any that throws.
  static func renderFrames(_ session: NativeSwiftDocumentSession, _ label: String) {
    for frame in 0..<frameCount {
      #expect(throws: Never.self, "\(label), frame \(frame)") {
        _ = try session.snapshot(timeSeconds: TimeInterval(frame) * frameSeconds)
      }
    }
  }
}

/// AndroidX's `SpringStopEngine` (SpringStopEngine.java:172-250), mass 1 and no boundary, from
/// rest at 0: the reference the Swift spring must match.
struct AndroidXSpring {
  let stiffness: Double
  let damping: Double
  let target: Double
  var position = 0.0
  var velocity = 0.0
  let stopThreshold = Double(HostValueEdgeDocuments.Spring.stopThreshold)
  /// AndroidX's cap on one frame's sub-steps (SpringStopEngine.java:232).
  let maximumSubsteps = 1_000

  init(stiffness: Double, damping: Double, target: Double) {
    self.stiffness = stiffness
    self.damping = damping
    self.target = target
  }

  /// Advances one frame and returns the position, as `SpringStopEngine.getInterpolation` does.
  mutating func position(afterFrameOf frameSeconds: Double) -> Double {
    let requestedSubsteps = 1 + 9 * (stiffness.squareRoot() * frameSeconds * 4)
    // Java's `(int)` cast reads NaN, a negative stiffness's square root, as 0; `Int(_:)` traps.
    let substeps =
      requestedSubsteps.isNaN ? 0 : Int(min(requestedSubsteps, Double(maximumSubsteps)))
    let dt = frameSeconds / Double(substeps)
    for _ in 0..<substeps {
      let displacement = position - target
      let acceleration = -stiffness * displacement - damping * velocity
      let averageVelocity = velocity + acceleration * dt / 2
      let averageDisplacement = position + dt * averageVelocity / 2 - target
      let adjustedAcceleration = -averageDisplacement * stiffness - averageVelocity * damping
      let velocityDelta = adjustedAcceleration * dt
      let adjustedAverageVelocity = velocity + velocityDelta / 2
      velocity += Double(Float(velocityDelta))
      position += Double(Float(adjustedAverageVelocity * dt))
    }
    let displacement = position - target
    let energy = velocity * velocity + stiffness * displacement * displacement
    if (energy / stiffness).squareRoot() <= stopThreshold { position = target }
    return Double(Float(position))
  }
}
