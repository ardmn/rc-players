package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * An action before the first frame keeps main's path: it computes each copied text again from the
 * current values. AndroidX copies what its load pass computed (`CoreDocument.java:1596-1666`, Codex
 * r10 probes on the same bytes); matching it is tracked as a separate task.
 */
class RcNativeSnapshotInitialTextTest {
  @Test
  fun aClickOnAFreshlyOpenedDocumentComputesTheTextFromTheDeclaredValues() {
    val copied = OPENED_TEXTS.keys.associateWith { fixture -> copiedOnClick(fixture) {} }

    assertEquals(OPENED_TEXTS, copied)
  }

  @Test
  fun aClickAfterAHostWriteBeforeTheFirstFrameComputesTheTextFromTheWrite() {
    val copied = HOST_WRITES.mapValues { (fixture, writes) ->
      copiedOnClick(fixture) { state ->
        writes.forEach { (name, value) -> state.setNamedValue(name, value) }
      }
    }

    assertEquals(TEXTS_AFTER_HOST_WRITES, copied)
  }

  @Test
  fun aClickBeforeTheFirstSnapshotSendsATextACanvasFormatsDirectly() {
    // Codex r10 P1: a TextFromFloat directly in a CanvasLayout, with no CANVAS_OPERATIONS block.
    val session = RcNativeSnapshotSession(fixtureBytes("canvas-set.rc"))

    val sent = session.click(componentId = CANVAS_BUTTON_ID, timeSeconds = 0f).events.single()

    assertEquals(CANVAS_FORMATTED_COUNT, sent.textValue)
  }

  @Test
  fun aClickAfterARefusedFirstSnapshotComputesTheTextFromTheAdvancedNumber() {
    // Codex r10 P2 3: the refused frame advanced the accumulator, which a refusal keeps (separate
    // task); AndroidX sends its load pass's 21.
    val session = RcNativeSnapshotSession(fixtureBytes("bad-first.rc"))
    runCatching { session.setFloat(name = FONT_SIZE_NAME, value = 0f, timeSeconds = 0f) }

    val sent = session.click(componentId = ACCUMULATOR_BUTTON_ID, timeSeconds = 0f).events.single()

    assertEquals(ACCUMULATOR_AFTER_REFUSAL, sent.textValue)
  }

  /** What the fixture's one string-copy action copies on a click after [beforeClick]. */
  private fun copiedOnClick(fixture: String, beforeClick: (RcPlayerState) -> Unit): String? {
    val document = RcDocumentCodec.decode(fixtureBytes(fixture))
    val copy = document.operations.filterIsInstance<RcValueStringChangeAction>().single()
    val state = RcPlayerState(document)
    beforeClick(state)

    state.executeClick(
      RcClickActionBlock(listOf(RcLinkedNode.Operation(copy)), RcClickActionType.CLICK),
    )
    return state.text(copy.targetValueId)
  }

  private fun fixtureBytes(fixture: String): ByteArray =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/copied-text/$fixture")) {
        "missing fixture /rc-fixtures/copied-text/$fixture"
      }
      .use { it.readBytes() }
}

/**
 * Setter documents written by the Swift `RcCreation` setter tests and what main's path copies on
 * the first click. AndroidX: `Count 3`, `Next 4`, `Before`, `Before`, `Count 21`.
 */
private val OPENED_TEXTS =
  mapOf(
    "no-frame.rc" to "Count 3",
    "arithmetic-false.rc" to "Next 0",
    "mixed-false.rc" to "Off",
    "select-no-frame.rc" to "Off",
    "simple.rc" to "Count 20",
  )

private val HOST_WRITES: Map<String, List<Pair<String, RcNamedValue>>> =
  mapOf(
    "no-frame.rc" to listOf("USER:count" to RcNamedValue.Integer(7)),
    "arithmetic-false.rc" to listOf("USER:count" to RcNamedValue.Integer(7)),
    "select-no-frame.rc" to
      listOf("USER:flag" to RcNamedValue.Integer(0), "USER:source" to RcNamedValue.Text("After")),
    "copy-host.rc" to listOf("USER:source" to RcNamedValue.Text("After")),
  )

/**
 * A computed text is computed from the write; a direct copy copies it. AndroidX: `Count 3`, `Next
 * 4`, `Before`, `After`.
 */
private val TEXTS_AFTER_HOST_WRITES =
  mapOf(
    "no-frame.rc" to "Count 7",
    "arithmetic-false.rc" to "Next 0",
    "select-no-frame.rc" to "Off",
    "copy-host.rc" to "After",
  )

/** canvas-set.rc: the canvas's click formats `3` (Codex r10 Extra.kt). */
private const val CANVAS_BUTTON_ID = 3
private const val CANVAS_FORMATTED_COUNT = "3"

/** bad-first.rc: `x = 20`, `x = x + 1` each frame, a text of font size [FONT_SIZE_NAME]. */
private const val ACCUMULATOR_BUTTON_ID = 3
private const val FONT_SIZE_NAME = "size"

/** What main's path sends after the refusal. */
private const val ACCUMULATOR_AFTER_REFUSAL = "22"
