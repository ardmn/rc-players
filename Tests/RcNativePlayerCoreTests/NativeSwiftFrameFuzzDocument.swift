import Foundation

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The documents of `NativeSwiftFrameFuzzTests`: a seeded choice of the features a frame, a paint
/// pass and a host call interact through, written with the suites' shared `Writer` builders.
struct FrameFuzzRecipe: Hashable, Sendable, CustomStringConvertible {
  typealias Spec = SizeAnimationPaintSpec
  typealias Boundary = NativeSwiftFrameBoundaryTests

  /// One RPN step `[left, right, operation]`: an operand is a literal or a value by id.
  struct Step: Hashable, Sendable {
    let left: FloatOperand
    let right: FloatOperand
    let operation: Int
    /// Written inside the canvas, where it runs each paint, rather than before the root.
    let inCanvas: Bool
  }

  enum FloatOperand: Hashable, Sendable {
    case literal(Float)
    case value(Int)

    var floatWord: FloatWord {
      switch self {
      case .literal(let number): .literal(number)
      case .value(let valueID): .variable(valueID)
      }
    }
  }

  /// One action of a canvas `RUN_ACTION`.
  enum CanvasAction: String, CaseIterable, Hashable, Sendable {
    case floatIncrement, floatLiteral, integerLiteral, integerIncrement, textWrite, sound
  }

  /// A root `RUN_ACTION` stepping `counter += 1`, drawn by the canvas.
  var counter = false
  /// The counter's `RUN_ACTION` also plays `counterSoundID`.
  var counterSound = false
  /// Float steps; a step may read a later one (a forward read) or the box's measured width.
  var steps: [Step] = []
  /// Canvas run actions, each drawn before and after by the registers it writes.
  var canvasActions: [[CanvasAction]] = []
  /// `seconds * 10`, drawn.
  var timeAnimated = false
  /// A tween following the host float, drawn.
  var tween = false
  /// The wall clock's second (`TimeAttribute`), drawn.
  var readsWallClock = false
  /// A box whose visibility follows the host integer `shown`, with a fade.
  var visibility = false
  /// A clickable box whose click steps `clickCounter += 1`, drawn.
  var click = false
  /// A scroll that settles on even notches.
  var scroll = false
  /// An event handler that writes the event's data to `eventDataID`.
  var event = false
  /// A tween following the box's measured width (a `ComponentValue`), drawn.
  var componentTween = false
  /// The named text `captionName`, which a `TextFromFloat` writes and the canvas's `TextMerge`
  /// reads; the merge's length is drawn. The merge is in the canvas because the View player
  /// runs root ops once at load (`NativeSwiftCanvasAndroidXDifferentialTests.rootOnceAtLoadReason`).
  var caption = false
  /// An impulse whose duration is the wall clock's `TIME_IN_SEC`, drawing in the canvas.
  var wallClockImpulse = false

  var description: String {
    var parts: [String] = []
    if counter { parts.append(counterSound ? "counter+sound" : "counter") }
    for (index, step) in steps.enumerated() {
      let place = step.inCanvas ? "canvas" : "top"
      parts.append(
        "step\(FrameFuzzIDs.firstStepID + index)@\(place)=[\(step.left),\(step.right),op\(step.operation)]"
      )
    }
    for actions in canvasActions { parts.append("runAction\(actions.map(\.rawValue))") }
    let flags: [(Bool, String)] = [
      (timeAnimated, "timeAnimated"), (tween, "tween"), (readsWallClock, "readsWallClock"),
      (visibility, "visibility"), (click, "click"), (scroll, "scroll"), (event, "event"),
      (componentTween, "componentTween"), (caption, "caption"),
      (wallClockImpulse, "wallClockImpulse"),
    ]
    parts += flags.filter(\.0).map(\.1)
    return parts.joined(separator: " ")
  }
}

/// The ids and names the fuzz documents use; the box and canvas are `SizeAnimationPaintSpec`'s.
enum FrameFuzzIDs {
  static let counterID = 600
  static let counterPlusOneID = 601
  static let actionFloatID = 610
  static let actionIntegerID = 611
  static let actionTextID = 612
  static let actionTextSourceID = 613
  static let actionTextLengthID = 614
  static let actionFloatPlusOneID = 615
  static let actionIntegerPlusOneID = 616
  static let hostFloatID = 620
  static let hostIntegerID = 621
  static let hostTextID = 622
  static let hostTextLengthID = 623
  static let firstStepID = 630
  static let timeAnimatedID = 640
  static let wallClockSecondID = 641
  static let tweenID = 642
  static let visibilityBoxID = 11
  static let shownID = 660
  static let clickCounterID = 670
  static let clickCounterPlusOneID = 671
  static let eventDataID = 680
  /// The event type and filter the handler takes.
  static let (eventType, eventFilter) = (5, 7)
  static let counterSoundID = 690
  static let componentTweenID = 643
  static let captionID = 650
  static let captionSuffixID = 651
  static let captionMergedID = 652
  static let captionNumberID = 653
  static let captionMergedLengthID = 654
  static let actionSoundID = 691
  static let counterSoundBytes = Data([1])
  static let actionSoundBytes = Data([2])
  static let hostFloatName = "USER:fuzzFloat"
  static let hostIntegerName = "USER:fuzzInteger"
  static let hostTextName = "USER:fuzzText"
  static let shownName = "USER:fuzzShown"
  static let captionName = "fuzzCaption"
  static let captionAtLoad = "seed"
  /// The number the document's `TextFromFloat` writes into the caption.
  static let captionNumber: Float = 12

  static let hostFloatAtLoad: Float = 3
  static let hostIntegerAtLoad = 3
  static let hostTextAtLoad = "ab"
  static let actionTextAtLoad = "ab"
  static let actionTextWritten = "abcdef"
  /// The literal a `floatLiteral` action writes, and an `integerLiteral` one.
  static let actionFloatLiteral: Float = 25
  static let actionIntegerLiteral = 9
  /// What `timeAnimatedID` multiplies the seconds by.
  static let timeScale: Float = 10
  /// The tween's length, in seconds.
  static let tweenSeconds: Float = 0.5
  /// The visibility box's side and its fade's length, in milliseconds.
  static let visibilityBoxSide: Float = 20
  static let fadeMilliseconds: Float = 300
  /// The first instant whose frame the label refuses (`refusingFontSizeWords`).
  static let refusingSeconds: Float = 1000
  /// The scroll layout a refused request carries: unlike every layout a host publishes
  /// (`settlingScrollMeasurement`), so a set the refusal left would show in a later frame.
  static let refusedScrollLayout = [
    NativeSwiftFrameBoundaryTests.settlingScrollBoxID: NativeSwiftScrollMeasurement(
      hostDimension: NativeSwiftFrameBoundaryTests.settlingScrollMeasurement.hostDimension,
      contentDimension: 2
        * NativeSwiftFrameBoundaryTests.settlingScrollMeasurement.contentDimension,
      maxScrollPosition: nil)
  ]
  /// The canvas rects every document draws first, in order: the host float, integer, text length.
  static let hostRectCount = 3
}

extension FrameFuzzRecipe {
  typealias IDs = FrameFuzzIDs

  /// The font size `max(0, min(12, (refusingSeconds - seconds) * 12))`: the good size before
  /// `refusingSeconds`, 0 (a refused frame) from it on, so a refused frame needs no host write.
  static var refusingFontSizeWords: [FloatWord] {
    let goodSize = Boundary.goodFontSize
    return [
      .literal(IDs.refusingSeconds), .variable(NativeSwiftSystemVariables.animationTime),
      .subtract, .literal(goodSize), .multiply, .literal(goodSize),
      .operation(NativeSwiftFloatOperator.min), .literal(0), .maximum,
    ]
  }

  /// The ids a step may read: the measured width, every step (earlier or later), and the
  /// registers the recipe declares.
  func readableIDs(stepCount: Int) -> [Int] {
    var readable = [Spec.widthID, IDs.hostFloatID]
    readable += (0..<stepCount).map { IDs.firstStepID + $0 }
    if counter { readable.append(IDs.counterID) }
    if timeAnimated { readable.append(IDs.timeAnimatedID) }
    return readable
  }

  /// The effects every new frame plays, in wire order: the counter's sound, then each sound of
  /// the canvas run actions.
  var effectsPerFrame: [NativeSwiftEvent] {
    let counterSounds =
      counter && counterSound
      ? [NativeSwiftEvent.playSound(id: IDs.counterSoundID, data: IDs.counterSoundBytes)] : []
    let actionSounds = canvasActions.joined().filter { $0 == .sound }.map { _ in
      NativeSwiftEvent.playSound(id: IDs.actionSoundID, data: IDs.actionSoundBytes)
    }
    return counterSounds + actionSounds
  }

  /// The measured components of a frame with the box `boxWidth` wide.
  func measured(boxWidth: Float) -> [Int: NativeSwiftMeasuredSize] {
    var sizes = Spec.box(width: boxWidth)
    if scroll {
      sizes.merge(Boundary.scrollBox(height: Boundary.firstScrollBoxHeight)) { first, _ in first }
    }
    return sizes
  }

  var documentData: Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      declareValues(document)
      for (index, step) in steps.enumerated() where !step.inCanvas {
        write(step, at: IDs.firstStepID + index, into: document)
      }
      document.root { root in
        if counter {
          root.runAction { actions in
            actions.setFloat(IDs.counterID, toExpression: IDs.counterPlusOneID)
            if counterSound { actions.playSound(IDs.counterSoundID) }
          }
        }
        Self.boxAndCanvas(root, canvas: drawCanvas)
        if click {
          root.clickableBox {
            $0.setFloat(IDs.clickCounterID, toExpression: IDs.clickCounterPlusOneID)
          }
        }
        if visibility { root.box(componentID: IDs.visibilityBoxID, fadingBox) }
        if scroll {
          root.box(componentID: Boundary.settlingScrollBoxID) { box in
            box.scrollFollowingTouchOnEvenNotches(
              positionID: Boundary.settlingScrollPositionID,
              maximumID: Boundary.settlingScrollMaximumID,
              notchMaximumID: Boundary.settlingScrollNotchMaximumID)
          }
        }
        Boundary.refusableLabel(root)
      }
    }
  }

  /// `CanvasWireOrderMatrix.layoutDocument`'s box and canvas, which AndroidX lays out at the
  /// view's width: the box binds its width to `widthID`, the canvas draws in its content.
  private static func boxAndCanvas(_ root: Writer, canvas: (Writer) -> Void) {
    typealias Matrix = CanvasWireOrderMatrix
    root.box(componentID: Spec.boxID) { box in
      box.width(.literal(1), type: NativeSwiftDimensionType.fill)
      box.height(.literal(Matrix.componentHeight))
      box.content(componentID: Matrix.boxContentID, Matrix.bindBoxWidth)
    }
    root.container(
      { canvasContainer in
        canvasContainer.width(.literal(1), type: NativeSwiftDimensionType.fill)
        canvasContainer.height(.literal(Matrix.componentHeight))
        canvasContainer.content(componentID: Matrix.canvasContentID, canvas)
      },
      opening: {
        $0.u8(NativeSwiftWireOpcode.layoutCanvas).int(Spec.canvasID)
          .int(ResolutionTestDocument.noLayoutAnimation)
      })
  }

  private func write(_ step: Step, at valueID: Int, into writer: Writer) {
    writer.floatExpression(
      valueID, [step.left.floatWord, step.right.floatWord, .operation(step.operation)])
  }

  private func declareValues(_ document: Writer) {
    document.floatExpression(Boundary.fontSizeID, Self.refusingFontSizeWords)
    document.text(id: Boundary.labelTextID, "label")
    declareHostRegisters(document)
    if counter {
      document.floatConstant(IDs.counterID, 0)
      document.floatExpression(IDs.counterPlusOneID, [.variable(IDs.counterID), .literal(1), .add])
      if counterSound { document.sound(IDs.counterSoundID, IDs.counterSoundBytes) }
    }
    if !canvasActions.isEmpty { declareActionTargets(document) }
    if timeAnimated {
      document.floatExpression(
        IDs.timeAnimatedID,
        [
          .variable(NativeSwiftSystemVariables.animationTime), .literal(IDs.timeScale),
          .multiply,
        ])
    }
    if tween {
      document.animatedFloat(
        IDs.tweenID, .variable(IDs.hostFloatID),
        animation: [
          Writer.literal(IDs.tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
        ])
    }
    if readsWallClock {
      document.timeAttribute(
        IDs.wallClockSecondID, NativeSwiftTimeAttributeType.second,
        of: Boundary.undeclaredInstantID)
    }
    if click {
      document.floatConstant(IDs.clickCounterID, 0)
      document.floatExpression(
        IDs.clickCounterPlusOneID, [.variable(IDs.clickCounterID), .literal(1), .add])
    }
    if componentTween {
      document.animatedFloat(
        IDs.componentTweenID, .variable(Spec.widthID),
        animation: [
          Writer.literal(IDs.tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
        ])
    }
    if caption { declareCaption(document) }
    if event {
      document.floatConstant(IDs.eventDataID, 0)
      document.eventHandler(
        type: IDs.eventType, filter: IDs.eventFilter, flags: 0, dataIDs: [IDs.eventDataID],
        condition: [.literal(1)]
      ) { _ in }
    }
  }

  private func declareHostRegisters(_ document: Writer) {
    document.floatConstant(IDs.hostFloatID, IDs.hostFloatAtLoad)
    document.namedVariable(
      id: IDs.hostFloatID, type: NativeSwiftNamedVariableType.float, name: IDs.hostFloatName)
    document.integerConstant(IDs.hostIntegerID, IDs.hostIntegerAtLoad)
    document.namedVariable(
      id: IDs.hostIntegerID, type: NativeSwiftNamedVariableType.int, name: IDs.hostIntegerName)
    document.text(id: IDs.hostTextID, IDs.hostTextAtLoad)
    document.namedVariable(
      id: IDs.hostTextID, type: NativeSwiftNamedVariableType.string, name: IDs.hostTextName)
    document.textLength(IDs.hostTextLengthID, of: IDs.hostTextID)
    if visibility {
      document.integerConstant(IDs.shownID, NativeSwiftVisibility.visible)
      document.namedVariable(
        id: IDs.shownID, type: NativeSwiftNamedVariableType.int, name: IDs.shownName)
    }
  }

  private func declareCaption(_ document: Writer) {
    document.text(id: IDs.captionID, IDs.captionAtLoad)
    document.namedVariable(
      id: IDs.captionID, type: NativeSwiftNamedVariableType.string, name: IDs.captionName)
    document.text(id: IDs.captionSuffixID, "")
    document.floatConstant(IDs.captionNumberID, IDs.captionNumber)
    document.textFromFloat(IDs.captionID, .variable(IDs.captionNumberID))
  }

  private func declareActionTargets(_ document: Writer) {
    document.floatConstant(IDs.actionFloatID, 0)
    document.floatExpression(
      IDs.actionFloatPlusOneID, [.variable(IDs.actionFloatID), .literal(1), .add])
    document.integerConstant(IDs.actionIntegerID, 0)
    document.integerExpression(
      IDs.actionIntegerPlusOneID, [.variable(IDs.actionIntegerID), .literal(1), .add])
    document.text(id: IDs.actionTextID, IDs.actionTextAtLoad)
    document.text(id: IDs.actionTextSourceID, IDs.actionTextWritten)
    document.textLength(IDs.actionTextLengthID, of: IDs.actionTextID)
    if canvasActions.contains(where: { $0.contains(.sound) }) {
      document.sound(IDs.actionSoundID, IDs.actionSoundBytes)
    }
  }

  /// The ids the canvas draws a rect's right edge from, in drawing order: the host's
  /// (`hostRectCount`), the counter, the steps, each action's targets before and after it, then
  /// each feature's. A wall-clock impulse draws its rects after these.
  var drawnRectIDs: [Int] {
    var drawnIDs = [IDs.hostFloatID, IDs.hostIntegerID, IDs.hostTextLengthID]
    if counter { drawnIDs.append(IDs.counterID) }
    drawnIDs += steps.indices.map { IDs.firstStepID + $0 }
    for _ in canvasActions { drawnIDs += Self.actionTargets + Self.actionTargets }
    return drawnIDs + drawnFeatureIDs
  }

  private static let actionTargets = [
    IDs.actionFloatID, IDs.actionIntegerID, IDs.actionTextLengthID,
  ]

  private var drawnFeatureIDs: [Int] {
    let features: [(Bool, Int)] = [
      (timeAnimated, IDs.timeAnimatedID), (tween, IDs.tweenID),
      (readsWallClock, IDs.wallClockSecondID), (click, IDs.clickCounterID),
      (componentTween, IDs.componentTweenID), (caption, IDs.captionMergedLengthID),
    ]
    return features.filter(\.0).map(\.1)
  }

  /// The canvas, drawing `drawnRectIDs` in order.
  private func drawCanvas(_ canvas: Writer) {
    for hostID in [IDs.hostFloatID, IDs.hostIntegerID, IDs.hostTextLengthID] {
      canvas.drawRect(widthFrom: hostID)
    }
    if counter { canvas.drawRect(widthFrom: IDs.counterID) }
    for (index, step) in steps.enumerated() {
      let stepID = IDs.firstStepID + index
      if step.inCanvas { write(step, at: stepID, into: canvas) }
      canvas.drawRect(widthFrom: stepID)
    }
    for actions in canvasActions {
      for target in Self.actionTargets { canvas.drawRect(widthFrom: target) }
      canvas.runAction { run in
        for action in actions { Self.write(action, into: run) }
      }
      for target in Self.actionTargets { canvas.drawRect(widthFrom: target) }
    }
    if caption {
      canvas.textMerge(into: IDs.captionMergedID, IDs.captionID, IDs.captionSuffixID)
      canvas.textLength(IDs.captionMergedLengthID, of: IDs.captionMergedID)
    }
    for drawnID in drawnFeatureIDs { canvas.drawRect(widthFrom: drawnID) }
    if wallClockImpulse { Self.wallClockImpulse(canvas) }
  }

  /// `NativeSwiftFrameBoundaryTests.impulseDocument`'s impulse, open from 0 for `TIME_IN_SEC`
  /// seconds: whether it draws depends on the wall clock.
  private static func wallClockImpulse(_ canvas: Writer) {
    let opensAtSeconds: Float = 0
    let duration = FloatWord.variable(NativeSwiftSystemVariables.timeInSeconds)
    canvas.container(
      { impulse in
        impulse.drawRect(
          left: .literal(0), top: .literal(0), right: .literal(Boundary.impulseSetupRightEdge))
        impulse.container(
          { process in
            process.drawRect(
              left: .literal(0), top: .literal(0),
              right: .literal(Boundary.impulseProcessRightEdge))
          }, opening: { $0.u8(Boundary.impulseProcessOpcode) })
      },
      opening: {
        $0.u8(Boundary.impulseStartOpcode).int(duration.wireWord).float(opensAtSeconds)
      })
  }

  private static func write(_ action: CanvasAction, into run: Writer) {
    switch action {
    case .floatIncrement: run.setFloat(IDs.actionFloatID, toExpression: IDs.actionFloatPlusOneID)
    case .floatLiteral: run.setFloat(IDs.actionFloatID, to: IDs.actionFloatLiteral)
    case .integerLiteral: run.setInteger(IDs.actionIntegerID, to: IDs.actionIntegerLiteral)
    case .integerIncrement:
      run.setInteger(IDs.actionIntegerID, toExpression: IDs.actionIntegerPlusOneID)
    case .textWrite: run.setText(into: IDs.actionTextID, fromTextAt: IDs.actionTextSourceID)
    case .sound: run.playSound(IDs.actionSoundID)
    }
  }

  /// The visibility box's body: a fixed size, its visibility from `shownID`, a fade either way.
  private func fadingBox(_ box: Writer) {
    box.width(.literal(IDs.visibilityBoxSide))
    box.height(.literal(IDs.visibilityBoxSide))
    box.u8(NativeSwiftWireOpcode.modifierVisibility).int(IDs.shownID)
    NativeSwiftVisibilityTransitionTests.spec(
      box, motion: IDs.fadeMilliseconds, visibility: IDs.fadeMilliseconds,
      enter: NativeSwiftLayoutAnimation.fadeIn, exit: NativeSwiftLayoutAnimation.fadeOut)
  }
}

extension FrameFuzzRecipe {
  /// The step operations: none can divide, so a step stays finite unless a cycle grows.
  static let stepOperations = [
    NativeSwiftFloatOperator.add, NativeSwiftFloatOperator.sub, NativeSwiftFloatOperator.mul,
    NativeSwiftFloatOperator.max, NativeSwiftFloatOperator.min,
  ]
  static let maximumSteps = 4
  static let maximumCanvasActions = 2
  static let maximumActionsPerRun = 3
  /// The literals a step reads.
  static let stepLiterals: [Float] = [0, 1, 2, 5]

  /// A recipe drawn from `random`; `differentialOnly` leaves out what the AndroidX oracle cannot
  /// compare (see `NativeSwiftFrameFuzzAndroidXTests`).
  static func random(using random: inout SplitMix64, differentialOnly: Bool = false) -> Self {
    var recipe = FrameFuzzRecipe()
    recipe.counter = !differentialOnly && Bool.random(using: &random)
    recipe.counterSound = recipe.counter && Bool.random(using: &random)
    let stepCount = Int.random(in: 0...maximumSteps, using: &random)
    recipe.timeAnimated = Bool.random(using: &random)
    let readable = recipe.readableIDs(stepCount: stepCount)
    recipe.steps = (0..<stepCount).map { _ in
      Step(
        left: operand(readable, using: &random), right: operand(readable, using: &random),
        operation: stepOperations.randomElement(using: &random) ?? NativeSwiftFloatOperator.add,
        inCanvas: Bool.random(using: &random))
    }
    if !differentialOnly {
      let runCount = Int.random(in: 0...maximumCanvasActions, using: &random)
      recipe.canvasActions = (0..<runCount).map { _ in
        (0..<Int.random(in: 1...maximumActionsPerRun, using: &random)).compactMap { _ in
          CanvasAction.allCases.randomElement(using: &random)
        }
      }
      recipe.readsWallClock = Bool.random(using: &random)
      recipe.visibility = Bool.random(using: &random)
      recipe.click = Bool.random(using: &random)
      recipe.scroll = Int.random(in: 0..<4, using: &random) == 0
    }
    recipe.tween = Bool.random(using: &random)
    // Drawn last, so the differential corpus keeps its documents.
    recipe.event = !differentialOnly && Bool.random(using: &random)
    return recipe
  }

  private static func operand(_ readable: [Int], using random: inout SplitMix64) -> FloatOperand {
    Bool.random(using: &random)
      ? .literal(stepLiterals.randomElement(using: &random) ?? 1)
      : .value(readable.randomElement(using: &random) ?? Spec.widthID)
  }

  /// Every recipe one feature smaller than this one, for the shrinker.
  var simplerRecipes: [FrameFuzzRecipe] {
    var simpler: [FrameFuzzRecipe] = []
    func without(_ change: (inout FrameFuzzRecipe) -> Void) {
      var smaller = self
      change(&smaller)
      if smaller != self { simpler.append(smaller) }
    }
    without {
      $0.counter = false
      $0.counterSound = false
    }
    without { $0.counterSound = false }
    for index in canvasActions.indices {
      without { $0.canvasActions.remove(at: index) }
      for actionIndex in canvasActions[index].indices where canvasActions[index].count > 1 {
        without { $0.canvasActions[index].remove(at: actionIndex) }
      }
    }
    if let lastStep = steps.indices.last, !steps.isEmpty {
      // Only the last step goes, so the ids the others read keep their meaning.
      without { $0.steps.remove(at: lastStep) }
    }
    without { $0.timeAnimated = false }
    without { $0.tween = false }
    without { $0.readsWallClock = false }
    without { $0.visibility = false }
    without { $0.click = false }
    without { $0.scroll = false }
    without { $0.event = false }
    without { $0.componentTween = false }
    without { $0.caption = false }
    without { $0.wallClockImpulse = false }
    return simpler
  }
}
