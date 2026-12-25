@file:OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import org.jetbrains.skia.Bitmap

val RcComposeExecutionLimitsRenderTest by testSuite {
  test("custom limits and copies must be positive") {
    assertEquals(STANDARD_DRAW_LIMIT, RcComposeExecutionLimits().maximumDrawOperations)
    assertFailsWith<IllegalArgumentException> {
      RcComposeExecutionLimits(maximumDrawOperations = 0)
    }
    val limits = RcComposeExecutionLimits(maximumDrawOperations = AT_CAP)
    assertFailsWith<IllegalArgumentException> { limits.copy(maximumDrawOperations = -1) }
    assertEquals(BELOW_CAP, limits.copy(maximumDrawOperations = BELOW_CAP).maximumDrawOperations)
    assertEquals(AT_CAP, limits.maximumDrawOperations)
  }

  test("players sharing one prepared document can use different limits") {
    val prepared = RcPreparedDocument(blueRectangle())
    val tightFailures = mutableListOf<String>()
    val wideFailures = mutableListOf<String>()
    val tight =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(
          prepared = prepared,
          executionLimits = RcComposeExecutionLimits(maximumDrawOperations = BELOW_CAP),
          onEvent = tightFailures.failureRecorder(),
        )
      }
    val wide =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(
          prepared = prepared,
          executionLimits = RcComposeExecutionLimits(maximumDrawOperations = AT_CAP),
          onEvent = wideFailures.failureRecorder(),
        )
      }
    try {
      assertEquals(UNDRAWN, tight.centerPixel(0L))
      assertEquals(BLUE, wide.centerPixel(0L))
      assertEquals(LIMIT_ERROR, tightFailures.single())
      assertEquals(emptyList(), wideFailures)
    } finally {
      wide.close()
      tight.close()
    }
  }

  test("changing the limit redraws the same encoded document") {
    val bytes = RcDocumentCodec.encode(blueRectangle())
    val limits = mutableStateOf(RcComposeExecutionLimits(maximumDrawOperations = BELOW_CAP))
    val failures = mutableListOf<String>()
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(
          bytes = bytes,
          executionLimits = limits.value,
          onEvent = failures.failureRecorder(),
        )
      }
    try {
      assertEquals(UNDRAWN, scene.centerPixel(0L))
      assertEquals(1, failures.size)

      limits.value = limits.value.copy(maximumDrawOperations = AT_CAP)
      assertEquals(BLUE, scene.centerPixel(NEXT_FRAME))
      assertEquals(1, failures.size)

      limits.value = limits.value.copy(maximumDrawOperations = BELOW_CAP)
      assertEquals(UNDRAWN, scene.centerPixel(NEXT_FRAME * 2))
      assertEquals(listOf(LIMIT_ERROR, LIMIT_ERROR), failures)
    } finally {
      scene.close()
    }
  }

  test("changing the limit keeps the runtime session") {
    val document = blueRectangle()
    val openedStates = mutableListOf<RcPlayerState>()
    val probe =
      object : RcExtensionOperation {
        override val opcode = PROBE_OPCODE
        override val extensionId = PROBE_NAME
      }
    val extensions =
      RcPlayerExtensions(
        object : RcPlayerExtension {
          override val wire =
            object : RcWireExtension {
              override val id = PROBE_NAME
              override val codecs = emptyList<Nothing>()
            }

          override fun createSession(
            document: RcDocument,
            state: RcPlayerState,
          ): RcExtensionSession {
            openedStates += state
            return object : RcExtensionSession {
              override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {}
            }
          }
        },
      )
    val prepared =
      RcPreparedDocument(document.copy(operations = listOf(probe) + document.operations))
    val admitted =
      RcComposeExecutionLimits(maximumDrawOperations = prepared.document.operations.size)
    val selected = mutableStateOf(admitted)
    val failures = mutableListOf<String>()
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        CompositionLocalProvider(LocalRcPlayerExtensions provides extensions) {
          RcComposePlayer(
            prepared = prepared,
            executionLimits = selected.value,
            onEvent = failures.failureRecorder(),
          )
        }
      }
    try {
      assertEquals(BLUE, scene.centerPixel(0L))
      assertEquals(1, openedStates.size)
      selected.value = admitted.copy(maximumDrawOperations = AT_CAP)
      assertEquals(UNDRAWN, scene.centerPixel(NEXT_FRAME))
      assertEquals(LIMIT_ERROR, failures.single())
      assertEquals(1, openedStates.size)
    } finally {
      scene.close()
    }
  }

  test("nested draw keeps the limit chosen by its outer draw") {
    val selectedLimit = mutableIntStateOf(AT_CAP)
    val pool = RcOffscreenTargetPool(drawOperationLimit = selectedLimit)
    pool.enterDraw()
    pool.countDrawOperation()

    selectedLimit.intValue = BELOW_CAP
    pool.enterDraw()
    pool.countDrawOperation()
    assertFailsWith<RcDrawOperationLimitExceeded> { pool.countDrawOperation() }
    pool.leaveDraw(failed = true)
    pool.leaveDraw(failed = true)

    pool.enterDraw()
    pool.countDrawOperation()
    assertFailsWith<RcDrawOperationLimitExceeded> { pool.countDrawOperation() }
    pool.leaveDraw(failed = true)
  }
}

private const val STANDARD_DRAW_LIMIT = 20_000

private const val BELOW_CAP = 1

private const val AT_CAP = 2

private const val SIZE = 10

private const val NEXT_FRAME = 16_000_000L

private const val BLUE = 0xff0000ff.toInt()

/** Nothing drawn: the scene's transparent background. */
private const val UNDRAWN = 0

private const val PROBE_OPCODE = 255

private const val PROBE_NAME = "execution-limit-probe"

private const val LIMIT_ERROR = "Too many operations executed"

private fun blueRectangle(): RcDocument {
  val zero = RcFloatWord.literal(0f)
  val edge = RcFloatWord.literal(SIZE.toFloat())
  return RcDocument(
    header = RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
    operations =
      listOf(RcPaintData(listOf(4, BLUE)), RcDraw4(RcOpcodes.DRAW_RECT, zero, zero, edge, edge)),
  )
}

/**
 * Records the player's [RcPlayerEvent.PlaybackFailure]s: a frame past its budget stops, undrawn.
 */
private fun MutableList<String>.failureRecorder(): (RcPlayerEvent) -> Unit = {
  if (it is RcPlayerEvent.PlaybackFailure) add(it.reason)
}

private fun ImageComposeScene.centerPixel(nanos: Long): Int =
  Bitmap().use { pixels ->
    pixels.allocN32Pixels(SIZE, SIZE)
    render(nanos).use { image -> check(image.readPixels(pixels)) }
    pixels.getColor(SIZE / 2, SIZE / 2)
  }
