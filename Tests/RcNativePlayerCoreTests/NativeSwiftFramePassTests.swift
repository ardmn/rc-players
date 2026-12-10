import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame's walks (`NativeSwiftDocumentSession.resolveFrame`): the chain and paint walks run a
/// subset of the steps, and must draw what walks over every step draw.
@Suite struct NativeSwiftFramePassTests {
  private typealias Spec = SizeAnimationPaintSpec
  private typealias Programs = NativeSwiftSizeAnimationPaintOrderTests

  /// Mutants per fuzz seed: enough to reach hostile step orders while the suite stays in the
  /// core loop's minutes.
  private static let mutantsPerSeed = 4
  private static let fuzzSeedValue: UInt64 = 0x5EED
  /// The frame times each document resolves at: a first frame, then one a clock moved.
  private static let frameTimes: [TimeInterval] = [0, 0.5]
  /// Every bound component's laid-out size.
  private static let laidOut = NativeSwiftMeasuredSize(width: 48, height: 32)

  /// The fuzz corpus and every generated canvas program of the size-animation spec.
  private static func corpus() throws -> [(label: String, data: Data)] {
    var documents: [(label: String, data: Data)] = []
    NativeSwiftFuzzTests.forEachCase(
      of: try NativeSwiftFuzzTests.seeds(), iterations: mutantsPerSeed, seedValue: fuzzSeedValue
    ) { label, data, _ in documents.append((label, data)) }
    let programs =
      Programs.floatPrograms + Programs.mixedPrograms + Programs.chainPrograms
      + Programs.paintFieldPrograms + Programs.shaderPrograms + Programs.matrixOrderPrograms
    return documents + programs.map { ("\($0)", programDocument($0)) }
  }

  private static func programDocument(_ program: [Programs.Step]) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: Spec.boxID, into: Spec.widthID)
      Programs.writeValues(document)
      document.root { root in
        root.box(componentID: Spec.boxID)
        root.canvas(componentID: Spec.canvasID) { canvas in
          for step in program { Programs.write(step, into: canvas) }
        }
      }
    }
  }

  /// What each frame of `session` drew with `passes`: every draw and `PaintData` result, or the
  /// frame's error.
  private static func drawnFrames(
    _ session: NativeSwiftDocumentSession, passes: ParsedFramePasses
  ) -> [String] {
    let measured = Dictionary(
      uniqueKeysWithValues: session.document.sizeBoundComponentIDs.map { ($0, laidOut) })
    return frameTimes.map { time in
      do {
        try session.resolveFrame(
          timeSeconds: time, wallClock: nil, measuredComponents: measured, runsDocument: true,
          passes: passes)
        return "\(session.frameDraws) \(session.framePaints)"
      } catch {
        return "\(error)"
      }
    }
  }

  /// Over the corpus, the frames `variant` of each document's passes draws differ from its own
  /// in the documents listed; `isExercised` counts the documents whose passes it applies to.
  private static func differences(
    variant: (ParsedFramePasses, ParsedDocument) -> ParsedFramePasses,
    isExercised: (ParsedFramePasses) -> Bool
  ) throws -> (exercised: Int, differing: [String]) {
    var (exercised, differing) = (0, [String]())
    for (label, data) in try corpus() {
      guard let session = try? NativeSwiftDocumentSession.open(data: data),
        let copy = try? NativeSwiftDocumentSession.open(data: data)
      else { continue }
      let passes = session.document.framePasses
      guard isExercised(passes) else { continue }

      exercised += 1
      let own = drawnFrames(session, passes: passes)
      let other = drawnFrames(copy, passes: variant(passes, copy.document))
      if own != other { differing.append(label) }
    }
    return (exercised, differing)
  }

  /// Walks in wire order over every value step, as many as the forward reads among them: a chain
  /// of reads moves at most one forward read per walk, so these leave every chain settled.
  private static func wireOrderWalksUntilSettled(
    _ passes: ParsedFramePasses, _ document: ParsedDocument
  ) -> ParsedDependencyOrderWalk {
    let graph = ParsedStepGraph(
      steps: document.resolutionSteps, idLists: document.idLists, dataMaps: document.dataMaps)
    let forwardReads = passes.valueWalk.reduce(0) { count, step in
      count + graph.reads[step].filter(\.isForward).count
    }
    let walk = passes.valueWalk.map {
      ParsedDependencyOrderWalk.Step(index: $0, restoredReads: [], keptWrites: [])
    }
    return ParsedDependencyOrderWalk(
      steps: Array(repeating: walk, count: forwardReads).flatMap { $0 }, restoredEnds: [],
      slotCount: 0)
  }

  @Test func settlingOnlyTheChainsStepsDrawsAsSettlingEveryStep() throws {
    let (exercised, differing) = try Self.differences(
      variant: { passes, document in
        ParsedFramePasses(
          firstWalk: passes.firstWalk, valueWalk: passes.valueWalk,
          settleWalk: Self.wireOrderWalksUntilSettled(passes, document),
          paintWalk: passes.paintWalk, cycleSteps: passes.cycleSteps,
          cycleOutputIDs: passes.cycleOutputIDs, hasCycle: passes.hasCycle)
      },
      isExercised: { !$0.settleWalk.steps.isEmpty })

    #expect(exercised > 0)
    #expect(differing.isEmpty, "\(differing.count) of \(exercised): \(differing.prefix(10))")
  }

  @Test func thePaintWalksPositionalClosureDrawsAsAWalkOfEveryStep() throws {
    let (exercised, differing) = try Self.differences(
      variant: { passes, document in
        let cyclicSteps = Set(passes.firstWalk).subtracting(passes.valueWalk).sorted()
        let cycleSteps = cyclicSteps.map { step in
          var outputIDs: [Int] = []
          document.resolutionSteps[step].forEachOutputID { outputID, _ in
            outputIDs.append(outputID)
          }
          return (step: step, outputIDs: outputIDs)
        }
        return ParsedFramePasses(
          firstWalk: passes.firstWalk, valueWalk: passes.valueWalk,
          settleWalk: passes.settleWalk,
          paintWalk: Array(document.resolutionSteps.indices), cycleSteps: cycleSteps,
          cycleOutputIDs: Array(Set(cycleSteps.flatMap(\.outputIDs))),
          hasCycle: passes.hasCycle)
      },
      isExercised: { !$0.paintWalk.isEmpty })

    #expect(exercised > 0)
    #expect(differing.isEmpty, "\(differing.count) of \(exercised): \(differing.prefix(10))")
  }

  /// `draw y; x = 1; y = x + z; x = 5; z = x + v; v = 10`: the chain `y <- z <- v` settles, and
  /// `y` reads the `x` before the rewrite while `z`, which `y` waits for, reads the one after.
  private enum RewrittenRead {
    static let rewrittenID = 390
    static let chainEndID = 391
    static let chainMiddleID = 392
    static let chainStartID = 393
    static let earlierX: Float = 1
    static let laterX: Float = 5
    static let chainStart: Float = 10
  }

  @Test func aSettledChainReadsARewrittenIdAsItsWriterBeforeTheReadLeftIt() throws {
    typealias Ids = RewrittenRead
    let host = try Spec.laidOutSession(
      values: { document in
        for valueID in [Ids.chainEndID, Ids.chainMiddleID, Ids.chainStartID] {
          document.floatConstant(valueID, 0)
        }
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: Ids.chainEndID)
        canvas.floatConstant(Ids.rewrittenID, Ids.earlierX)
        canvas.floatExpression(
          Ids.chainEndID, [.variable(Ids.rewrittenID), .variable(Ids.chainMiddleID), FloatWord.add])
        canvas.floatConstant(Ids.rewrittenID, Ids.laterX)
        canvas.floatExpression(
          Ids.chainMiddleID,
          [.variable(Ids.rewrittenID), .variable(Ids.chainStartID), FloatWord.add])
        canvas.floatConstant(Ids.chainStartID, Ids.chainStart)
      })

    let drawn = Spec.rectRightEdges(try host.commands())

    #expect(drawn == [Ids.earlierX + Ids.laterX + Ids.chainStart])
  }

  /// A counter `c = c + 1` in a canvas that also reads a host float, as AndroidX steps it once
  /// per pass (androidx-logs/out-counter-rest.txt); we step it once per frame.
  private static let counterID = 380
  private static let hostFloatID = 350
  private static let hostFloatName = "hostFloat"
  private static let initialHostFloat: Float = 3
  private static let hostWrittenFloat: Float = 13
  private static let counterStep: Float = 1
  /// How many paints a host asks for between two frames.
  private static let paintsBetweenFrames = 3

  private static func counterSession() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        document.floatConstant(counterID, 0)
        document.floatConstant(hostFloatID, initialHostFloat)
        document.namedVariable(
          id: hostFloatID, type: NativeSwiftNamedVariableType.float, name: hostFloatName)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: Spec.widthID)
        canvas.floatExpression(
          counterID, [.variable(counterID), .literal(counterStep), FloatWord.add])
        canvas.drawRect(widthFrom: counterID)
        canvas.drawRect(widthFrom: hostFloatID)
      })
  }

  @Test func aCounterStepsOncePerFrameAcrossPaintsAfterAHostWrite() throws {
    let host = try Self.counterSession()
    let frameCounter = try #require(Spec.rectRightEdges(try host.commands())[1])
    #expect(host.session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))

    let paints = try (0..<Self.paintsBetweenFrames).map { _ in
      Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))
    }
    let nextFrame = Spec.rectRightEdges(try host.layOut(timeSeconds: 1))

    let framePaint = [Spec.shownWidth, frameCounter, Self.initialHostFloat]
    #expect(paints.allSatisfy { $0 == framePaint }, "\(paints)")
    #expect(
      nextFrame == [Spec.laidOutWidth, frameCounter + Self.counterStep, Self.hostWrittenFloat])
  }
}
