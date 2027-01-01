package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcParticleRuntimeTest by testSuite {
  test("initializes from index and evolves deterministically") {
    val state = state(definition(3, listOf(indexExpression())))
    val loop =
      RcParticleLoop(
        50,
        emptyList(),
        listOf(listOf(reference(VARIABLE), literal(1f), operator(1))),
      )

    var visits = 0
    state.forEachParticle(loop) { visits++ }

    assertEquals(3, visits)
    assertEquals(listOf(listOf(1f), listOf(2f), listOf(3f)), state.particleSnapshot(50))
  }

  test("a create in the draw stream reseeds evolved particles") {
    val definition = definition(3, listOf(indexExpression()))
    val state = state(definition)
    val loop =
      RcParticleLoop(
        50,
        emptyList(),
        listOf(listOf(reference(VARIABLE), literal(1f), operator(1))),
      )
    state.forEachParticle(loop) {}
    state.forEachParticle(loop) {}
    assertEquals(listOf(listOf(2f), listOf(3f), listOf(4f)), state.particleSnapshot(50))

    // The View player paints `ParticlesCreate` each frame, which seeds the system again.
    state.seedParticles(definition)

    assertEquals(listOf(listOf(0f), listOf(1f), listOf(2f)), state.particleSnapshot(50))
  }

  /**
   * A create and a loop in the same draw stream, painted frame after frame, as the corpus's
   * `particle_linear_drift` lays them out: `x = 20 + i * 25`, stepped by `vx = 2.5`.
   *
   * AndroidX's `CoreDocument.paint` paints the create before the loop on every frame, so each frame
   * shows the particles one step past their seed — 22.5, 47.5, … — and never further. That is what
   * remote-core at androidx-main produces when the corpus's own gold generator (its
   * `HeadlessRemoteContext` and paint loop) runs these documents; the corpus's particle golds,
   * which accumulate a step per frame, do not match it (`RC_CONFORMANCE_PUSHBACK.md` §26).
   */
  test("a create before its loop holds the simulation one step past its seed every frame") {
    val definition =
      definition(
        3,
        listOf(listOf(literal(20f), operator(70), literal(25f), operator(3), operator(1))),
      )
    val state = state(definition)
    val loop =
      RcParticleLoop(
        50,
        emptyList(),
        listOf(listOf(reference(VARIABLE), literal(2.5f), operator(1))),
      )

    repeat(5) {
      state.seedParticles(definition)
      state.forEachParticle(loop) {}
      assertEquals(listOf(listOf(22.5f), listOf(47.5f), listOf(72.5f)), state.particleSnapshot(50))
    }
  }

  test("identical seeds and frame times produce identical random traces") {
    val random = listOf(operator(39))
    val first = state(definition(3, listOf(random)), randomSeed = 1234L)
    val second = state(definition(3, listOf(random)), randomSeed = 1234L)

    first.beginFrame(2.5f)
    second.beginFrame(2.5f)

    assertEquals(first.particleSnapshot(50), second.particleSnapshot(50))
  }

  test("initialization can read injected frame clock") {
    val definition = definition(1, listOf(listOf(reference(RcSystemVariables.CONTINUOUS_SEC))))
    val state = state(definition, initialFrameSeconds = 4.5f)

    assertEquals(listOf(listOf(4.5f)), state.particleSnapshot(50))
  }

  test("one particle comparison updates matching particles") {
    val state = state(definition(2, listOf(indexExpression())))
    val comparison =
      RcParticleCompare(
        50,
        0,
        literal(-1f),
        literal(-1f),
        listOf(reference(VARIABLE), literal(0f), operator(44)),
        listOf(listOf(reference(VARIABLE), literal(10f), operator(1))),
        emptyList(),
      )

    var visits = 0
    state.compareParticles(comparison) { visits++ }

    assertEquals(1, visits)
    assertEquals(listOf(listOf(0f), listOf(11f)), state.particleSnapshot(50))
  }

  test("two particle selectors can swap values") {
    val state = state(definition(2, listOf(indexExpression())))
    val comparison =
      RcParticleCompare(
        50,
        0,
        literal(-1f),
        literal(-1f),
        listOf(literal(1f)),
        listOf(listOf(reference(VARIABLE), operator(65))),
        listOf(listOf(reference(VARIABLE), operator(64))),
      )

    state.compareParticles(comparison) {}

    assertEquals(listOf(listOf(1f), listOf(0f)), state.particleSnapshot(50))
  }

  test("loops and comparisons over an undefined system draw nothing") {
    // `ParticlesLoop.paint` and `ParticlesCompare.paint` return when the id resolves to no
    // `ParticlesCreate`; neither runs its children nor fails the document.
    val state = state(definition(2, listOf(indexExpression())))
    val loop = RcParticleLoop(UNDEFINED, emptyList(), listOf(listOf(literal(1f))))
    val comparison =
      RcParticleCompare(
        UNDEFINED,
        0,
        literal(0f),
        literal(100f),
        listOf(literal(1f)),
        listOf(listOf(literal(2f))),
        listOf(listOf(literal(3f))),
      )

    var visits = 0
    state.forEachParticle(loop) { visits++ }
    state.compareParticles(comparison) { visits++ }

    assertEquals(0, visits)
    assertEquals(emptyList(), state.particleSnapshot(UNDEFINED))
    assertEquals(listOf(listOf(0f), listOf(1f)), state.particleSnapshot(50))
  }

  test("particle lifetime ceiling freezes instead of inventing a restart") {
    val state =
      state(
        definition(2, listOf(indexExpression())),
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1),
      )
    val loop =
      RcParticleLoop(
        50,
        emptyList(),
        listOf(listOf(reference(VARIABLE), literal(10f), operator(1))),
      )

    state.forEachParticle(loop) {}

    assertEquals(listOf(listOf(10f), listOf(11f)), state.particleSnapshot(50))

    state.beginFrame(1f)
    state.forEachParticle(loop) {}

    assertEquals(listOf(listOf(10f), listOf(11f)), state.particleSnapshot(50))
  }

  test("document restart equation still reinitializes at lifetime ceiling") {
    val state =
      state(
        definition(1, listOf(indexExpression())),
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1),
      )
    val loop =
      RcParticleLoop(
        50,
        listOf(literal(1f)),
        listOf(listOf(reference(VARIABLE), literal(10f), operator(1))),
      )

    state.forEachParticle(loop) {}

    assertEquals(listOf(listOf(0f)), state.particleSnapshot(50))
  }

  test("per frame work is bounded") {
    val state =
      state(
        definition(2, listOf(indexExpression())),
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1, maxWorkPerFrame = 3),
      )
    val loop = RcParticleLoop(50, emptyList(), listOf(listOf(reference(VARIABLE))))

    assertFailsWith<IllegalArgumentException> { state.forEachParticle(loop) {} }
  }

  test("a comparison's results are charged only to the particles it holds for") {
    val state =
      state(
        definition(10, listOf(indexExpression())),
        limits = RcParticleExecutionLimits(maxWorkPerFrame = 45),
      )
    val result = listOf(reference(VARIABLE), literal(10f), operator(1))
    // Ten conditions of three words, and one result of three. All ten results would be 70.
    val last =
      RcParticleCompare(
        50,
        0,
        literal(-1f),
        literal(-1f),
        listOf(reference(VARIABLE), literal(8.5f), operator(2)),
        listOf(result),
        emptyList(),
      )
    var bodies = 0

    state.compareParticles(last) { bodies++ }

    assertEquals(1, bodies)
    assertEquals(listOf(19f), state.particleSnapshot(50).last())
  }

  test("reseeding is charged to the per frame work budget") {
    val definition = definition(2, listOf(indexExpression()))
    val state =
      state(
        definition,
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1, maxWorkPerFrame = 3),
      )

    assertFailsWith<IllegalArgumentException> { state.seedParticles(definition) }
  }
}

private const val VARIABLE = 100

private const val UNDEFINED = 2

private fun state(
  definition: RcParticleDefine,
  randomSeed: Long = RcFloatExpressionEvaluator.DEFAULT_RANDOM_SEED,
  limits: RcParticleExecutionLimits = RcParticleExecutionLimits(),
  initialFrameSeconds: Float = 0f,
): RcPlayerState {
  val clock =
    object : RcTimeSource {
      override fun currentTimeMillis(): Long = (initialFrameSeconds * 1_000).toLong()

      override fun snapshot(epochMillis: Long): RcTimeSnapshot =
        RcTimeSnapshot(
          epochMillis,
          1970,
          1,
          1,
          1,
          0,
          0,
          initialFrameSeconds.toInt(),
          4,
        )
    }
  return RcPlayerState(
      RcDocument(RcHeader(RcVersion(0, 1, 0)), listOf(definition)),
      timeSource = clock,
      particleRandomSeed = randomSeed,
      particleLimits = limits,
    )
    .also { it.beginFrame(initialFrameSeconds, clock.currentTimeMillis()) }
}

private fun definition(count: Int, equations: List<List<RcFloatWord>>) =
  RcParticleDefine(50, count, List(equations.size) { VARIABLE + it }, equations)

private fun indexExpression() = listOf(operator(70))

private fun literal(value: Float) = RcFloatWord.literal(value)

private fun reference(id: Int) = RcFloatWord(0xff800000.toInt() or id)

private fun operator(offset: Int) =
  RcFloatWord(0xff800000.toInt() or (RcFloatExpressionEvaluator.OFFSET + offset))
