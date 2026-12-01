package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class RcParticleRuntimeTest {
  @Test
  fun initializesFromIndexAndEvolvesDeterministically() {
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

  /**
   * A register loads through `updateFloat`, as AndroidX's `loadFloat` (ParticlesLoop.java:378),
   * which a host's pin stops. Swift: `aHostPinnedParticleRegisterKeepsTheHostsValue`.
   */
  @Test
  fun aHostPinnedRegisterKeepsTheHostsValue() {
    val state =
      state(
        definition = definition(count = 1, equations = listOf(indexExpression())),
        registerName = REGISTER_NAME,
      )
    val loop =
      RcParticleLoop(
        id = 50,
        restartEquation = emptyList(),
        updateEquations = listOf(listOf(reference(VARIABLE), literal(1f), operator(1))),
      )
    val registersSeen = mutableListOf<Float?>()

    state.setNamedValue(
      hostName = REGISTER_NAME,
      value = RcNamedValue.FloatValue(HOST_REGISTER_VALUE),
    )
    state.forEachParticle(loop) { registersSeen += state.float(VARIABLE) }

    assertEquals(expected = listOf<Float?>(HOST_REGISTER_VALUE), actual = registersSeen)
  }

  @Test
  fun aCreateInTheDrawStreamReseedsEvolvedParticles() {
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

  @Test
  fun identicalSeedsAndFrameTimesProduceIdenticalRandomTraces() {
    val random = listOf(operator(39))
    val first = state(definition(3, listOf(random)), randomSeed = 1234L)
    val second = state(definition(3, listOf(random)), randomSeed = 1234L)

    first.beginFrame(2.5f)
    second.beginFrame(2.5f)

    assertEquals(first.particleSnapshot(50), second.particleSnapshot(50))
  }

  @Test
  fun initializationCanReadInjectedFrameClock() {
    val definition = definition(1, listOf(listOf(reference(RcSystemVariables.CONTINUOUS_SEC))))
    val state = state(definition, initialFrameSeconds = 4.5f)

    assertEquals(listOf(listOf(4.5f)), state.particleSnapshot(50))
  }

  @Test
  fun oneParticleComparisonUpdatesMatchingParticles() {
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

  @Test
  fun twoParticleSelectorsCanSwapValues() {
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

  @Test
  fun particleLifetimeCeilingFreezesInsteadOfInventingARestart() {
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

  @Test
  fun documentRestartEquationStillReinitializesAtLifetimeCeiling() {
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

  @Test
  fun perFrameWorkIsBounded() {
    val state =
      state(
        definition(2, listOf(indexExpression())),
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1, maxWorkPerFrame = 3),
      )
    val loop = RcParticleLoop(50, emptyList(), listOf(listOf(reference(VARIABLE))))

    assertFailsWith<IllegalArgumentException> { state.forEachParticle(loop) {} }
  }

  @Test
  fun reseedingIsChargedToThePerFrameWorkBudget() {
    val definition = definition(2, listOf(indexExpression()))
    val state =
      state(
        definition,
        limits = RcParticleExecutionLimits(maxLifetimeFrames = 1, maxWorkPerFrame = 3),
      )

    assertFailsWith<IllegalArgumentException> { state.seedParticles(definition) }
  }

  private fun state(
    definition: RcParticleDefine,
    randomSeed: Long = RcFloatExpressionEvaluator.DEFAULT_RANDOM_SEED,
    limits: RcParticleExecutionLimits = RcParticleExecutionLimits(),
    initialFrameSeconds: Float = 0f,
    registerName: String? = null,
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
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOfNotNull(
            definition,
            registerName?.let {
              RcNamedVariable(id = VARIABLE, type = RcNamedVariable.FLOAT_TYPE, name = it)
            },
          ),
        ),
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

  private companion object {
    const val VARIABLE = 100
    val REGISTER_NAME = RcHostNames.userName("register")

    /** No particle of these fixtures reaches it. */
    const val HOST_REGISTER_VALUE = 7.5f
  }
}
