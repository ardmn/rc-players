package ee.schimke.composeai.rccreation.common

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * `ImpulseOperation` / `ImpulseProcess` / `ParticlesCreate` / `ParticlesLoop` / `ParticlesCompare`
 * (opcodes 164, 165, 161, 163, 194) against the layout remote-core alpha26's `apply` methods write,
 * and the profile a document using them declares.
 */
class ParticleWriteTest {
  private val headerSize = RemoteDocumentWriter(100, 100).encodeToByteArray().size

  @Test
  fun anImpulseDefinesAndStepsAParticleSystem() {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(2)
    lateinit var initial: Array<FloatArray>
    var system = 0f
    writer.impulse(1.6f, Utils.asNan(7)) {
      initial =
        arrayOf(
          floatArrayOf(AnimatedFloatExpression.VAR1, 10f, AnimatedFloatExpression.MUL),
          floatArrayOf(AnimatedFloatExpression.RAND),
        )
      system = writer.createParticles(variables, initial, 3)
      writer.impulseProcess {
        writer.particlesLoop(
          system,
          null,
          arrayOf(
            floatArrayOf(variables[0], 1f, AnimatedFloatExpression.ADD),
            floatArrayOf(variables[1]),
          ),
        ) {}
      }
    }
    // The system, then each variable, in the order `RemoteComposeWriter.createParticles` takes
    // them.
    assertEquals(42, Utils.idFromNan(system))
    assertEquals(listOf(43, 44), variables.map(Utils::idFromNan))
    val bytes = writer.encodeToByteArray()
    assertContentEquals(
      bytes(164) +
        float(1.6f) +
        float(Utils.asNan(7)) +
        bytes(161) +
        int(42) +
        int(3) +
        int(2) +
        int(43) +
        int(3) +
        float(AnimatedFloatExpression.VAR1) +
        float(10f) +
        float(AnimatedFloatExpression.MUL) +
        int(44) +
        int(1) +
        float(AnimatedFloatExpression.RAND) +
        bytes(165) +
        bytes(163) +
        int(42) +
        int(0) +
        int(2) +
        int(3) +
        float(variables[0]) +
        float(1f) +
        float(AnimatedFloatExpression.ADD) +
        int(1) +
        float(variables[1]) +
        bytes(214) +
        bytes(214) +
        bytes(214),
      bytes.copyOfRange(headerSize, bytes.size),
    )
    // Level 7's base map reads every one of them: the header names no profile.
    assertEquals(0, profilesOf(bytes))

    val operations = RcDocumentCodec.decode(bytes).operations
    assertEquals(RcImpulseStart::class, operations[0]::class)
    val define = operations.filterIsInstance<RcParticleDefine>().single()
    assertEquals(listOf(43, 44), define.variableIds)
    assertEquals(3, define.particleCount)
    assertTrue(operations.any { it == RcImpulseProcess })
    val loop = operations.filterIsInstance<RcParticleLoop>().single()
    assertEquals(42, loop.id)
    assertEquals(emptyList(), loop.restartEquation)
    assertEquals(2, loop.updateEquations.size)
  }

  @Test
  fun aComparisonWritesItsBoundsConditionAndBothResults() {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(1)
    val system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
    writer.particlesComparison(
      system,
      flags = 0,
      min = -1f,
      max = -1f,
      condition = floatArrayOf(variables[0], 5f, AnimatedFloatExpression.SUB),
      then1 = arrayOf(floatArrayOf(0f)),
      then2 = arrayOf(floatArrayOf(variables[0], AnimatedFloatExpression.CMD2)),
      content = null,
    )
    val bytes = writer.encodeToByteArray()
    val body =
      bytes(194) +
        int(42) +
        short(0) +
        float(-1f) +
        float(-1f) +
        int(3) +
        float(variables[0]) +
        float(5f) +
        float(AnimatedFloatExpression.SUB) +
        int(1) +
        int(1) +
        float(0f) +
        int(1) +
        int(2) +
        float(variables[0]) +
        float(AnimatedFloatExpression.CMD2) +
        bytes(214)
    assertContentEquals(body, bytes.copyOfRange(bytes.size - body.size, bytes.size))
    val compare =
      RcDocumentCodec.decode(bytes).operations.filterIsInstance<RcParticleCompare>().single()
    assertEquals(42, compare.id)
    assertEquals(1, compare.secondEquations.size)
  }

  @Test
  fun aComparisonNamesTheAndroidxProfile() {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(1)
    val system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
    writer.particlesComparison(system, 0, -1f, -1f, null, arrayOf(floatArrayOf(0f)), null)
    assertEquals(0x200, profilesOf(writer.encodeToByteArray()))
    // A loop alone is in the base map, and names none.
    val loop = RemoteDocumentWriter(100, 100)
    val loopVariables = FloatArray(1)
    val loopSystem = loop.createParticles(loopVariables, arrayOf(floatArrayOf(0f)), 2)
    loop.particlesLoop(loopSystem, null, arrayOf(floatArrayOf(loopVariables[0]))) {}
    assertEquals(0, profilesOf(loop.encodeToByteArray()))
  }

  @Test
  fun aProfileThatHasTheOperationsWritesThem() {
    val writer =
      RemoteDocumentWriter(CreationDisplayInfo(100, 100, 160), null, RcPlatformProfiles.ANDROIDX7)
    val variables = FloatArray(1)
    writer.impulse(1f, 0f) {
      val system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
      writer.impulseProcess {
        writer.particlesLoop(system, null, arrayOf(floatArrayOf(variables[0]))) {}
        writer.particlesComparison(system, 0, -1f, -1f, null, arrayOf(floatArrayOf(1f)), null)
      }
    }
    val operations = RcDocumentCodec.decode(writer.encodeToByteArray()).operations
    assertEquals(1, operations.filterIsInstance<RcParticleCompare>().size)
  }

  /**
   * An impulse's initial pass runs on the window's first frame and its process on the rest: what
   * either declares is retired when it ends, so a later reader declares it again, but the particle
   * system and its variables stay.
   */
  @Test
  fun whatAnImpulsePassDeclaresIsRetiredWhenItEnds() {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(1)
    var system = 0f
    var initial = 0f
    var process = 0f
    writer.impulse(1f, 0f) {
      system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
      initial = writer.floatExpression(Utils.asNan(1), 2f, AnimatedFloatExpression.MUL)
      assertTrue(!writer.isRetired(Utils.idFromNan(initial)))
      writer.impulseProcess {
        assertTrue(writer.isRetired(Utils.idFromNan(initial)))
        process = writer.floatExpression(Utils.asNan(1), 3f, AnimatedFloatExpression.MUL)
        writer.particlesLoop(system, null, arrayOf(floatArrayOf(variables[0]))) {}
      }
      assertTrue(writer.isRetired(Utils.idFromNan(process)))
    }
    assertTrue(!writer.isRetired(Utils.idFromNan(system)))
    assertTrue(!writer.isRetired(Utils.idFromNan(variables[0])))
  }

  /**
   * What a loop's body declares from the particle's variables is the body's, and is declared again
   * in the next loop over the system; the variables themselves are bound by each loop in turn.
   */
  @Test
  fun aSecondLoopOverASystemBindsItsVariablesAgain() {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(1)
    val system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
    var first = 0f
    writer.particlesLoop(system, null, arrayOf(floatArrayOf(variables[0]))) {
      first = writer.floatExpression(variables[0], 2f, AnimatedFloatExpression.MUL)
    }
    assertTrue(writer.isRetired(Utils.idFromNan(first)))
    assertTrue(!writer.isRetired(Utils.idFromNan(variables[0])))
    writer.particlesLoop(system, null, arrayOf(floatArrayOf(variables[0]))) {
      writer.floatExpression(variables[0], 2f, AnimatedFloatExpression.MUL)
    }
    val loops =
      RcDocumentCodec.decode(writer.encodeToByteArray())
        .operations
        .filterIsInstance<RcParticleLoop>()
    assertEquals(2, loops.size)
  }

  @Test
  fun limitsAreChecked() {
    val writer = RemoteDocumentWriter(100, 100)
    assertFailsWith<IllegalArgumentException> {
      writer.createParticles(FloatArray(1), arrayOf(FloatArray(33)), 2)
    }
    assertFailsWith<IllegalArgumentException> {
      writer.createParticles(FloatArray(1), arrayOf(floatArrayOf(0f)), 8_001)
    }
    assertFailsWith<IllegalArgumentException> {
      writer.createParticles(FloatArray(2), arrayOf(floatArrayOf(0f)), 2)
    }
    val variables = FloatArray(1)
    val system = writer.createParticles(variables, arrayOf(floatArrayOf(0f)), 2)
    assertFailsWith<IllegalArgumentException> {
      writer.startParticlesLoop(system, FloatArray(33), arrayOf(floatArrayOf(0f)))
    }
  }

  /** The `DOC_PROFILES` (14) header property's value, or 0 when the header has none. */
  private fun profilesOf(bytes: ByteArray): Int {
    val count = readInt(bytes, 13)
    var offset = 17
    repeat(count) {
      val tag = readShort(bytes, offset) and 0x3ff
      val size = readShort(bytes, offset + 2)
      if (tag == 14) return readInt(bytes, offset + 4)
      offset += 4 + size
    }
    return 0
  }

  private fun readShort(bytes: ByteArray, at: Int): Int =
    ((bytes[at].toInt() and 0xff) shl 8) or (bytes[at + 1].toInt() and 0xff)

  private fun readInt(bytes: ByteArray, at: Int): Int =
    ((bytes[at].toInt() and 0xff) shl 24) or
      ((bytes[at + 1].toInt() and 0xff) shl 16) or
      ((bytes[at + 2].toInt() and 0xff) shl 8) or
      (bytes[at + 3].toInt() and 0xff)

  private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }

  private fun short(value: Int) = byteArrayOf((value ushr 8).toByte(), value.toByte())

  private fun int(value: Int) =
    byteArrayOf(
      (value ushr 24).toByte(),
      (value ushr 16).toByte(),
      (value ushr 8).toByte(),
      value.toByte(),
    )

  private fun float(value: Float) = int(value.toRawBits())
}
