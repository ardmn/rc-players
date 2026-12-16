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
 * An action before the first frame copies what opening the document computed, as AndroidX computes
 * every value when it loads a document (`CoreDocument.java:1596-1666`). Expected texts are the
 * AndroidX probe's (Codex r10, earlyAX.out and additional.out) on the same bytes.
 */
class RcNativeSnapshotInitialTextTest {
  @Test
  fun aClickOnAFreshlyOpenedDocumentCopiesWhatOpeningItComputed() {
    val copied = OPENED_TEXTS.keys.associateWith { fixture -> copiedOnClick(fixture) {} }

    assertEquals(OPENED_TEXTS, copied)
  }

  @Test
  fun aHostWriteBeforeTheFirstClickLeavesWhatOpeningTheDocumentComputed() {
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
  fun aClickAfterARefusedFirstSnapshotSendsWhatOpeningTheDocumentComputed() {
    // Codex r10 P2 3: the refused frame advances the accumulator; the copy is the load pass's.
    val session = RcNativeSnapshotSession(fixtureBytes("bad-first.rc"))
    runCatching { session.setFloat(name = FONT_SIZE_NAME, value = 0f, timeSeconds = 0f) }

    val sent = session.click(componentId = ACCUMULATOR_BUTTON_ID, timeSeconds = 0f).events.single()

    assertEquals(OPENED_ACCUMULATOR, sent.textValue)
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
 * Setter documents written by the Swift `RcCreation` setter tests and what AndroidX copies on the
 * first click after loading each.
 */
private val OPENED_TEXTS =
  mapOf(
    "no-frame.rc" to "Count 3",
    "arithmetic-false.rc" to "Next 4",
    "mixed-false.rc" to "Before",
    "select-no-frame.rc" to "Before",
    "simple.rc" to "Count 21",
  )

private val HOST_WRITES: Map<String, List<Pair<String, RcNamedValue>>> =
  mapOf(
    "no-frame.rc" to listOf("USER:count" to RcNamedValue.Integer(7)),
    "arithmetic-false.rc" to listOf("USER:count" to RcNamedValue.Integer(7)),
    "select-no-frame.rc" to
      listOf("USER:flag" to RcNamedValue.Integer(0), "USER:source" to RcNamedValue.Text("After")),
    "copy-host.rc" to listOf("USER:source" to RcNamedValue.Text("After")),
  )

/** A computed text keeps the load pass's value; a direct copy of the written text copies it. */
private val TEXTS_AFTER_HOST_WRITES =
  mapOf(
    "no-frame.rc" to "Count 3",
    "arithmetic-false.rc" to "Next 4",
    "select-no-frame.rc" to "Before",
    "copy-host.rc" to "After",
  )

/** canvas-set.rc: the canvas's click formats `3` (Codex r10 Extra.kt). */
private const val CANVAS_BUTTON_ID = 3
private const val CANVAS_FORMATTED_COUNT = "3"

/** bad-first.rc: `x = 20`, `x = x + 1` once at load, a text of font size [FONT_SIZE_NAME]. */
private const val ACCUMULATOR_BUTTON_ID = 3
private const val FONT_SIZE_NAME = "size"
private const val OPENED_ACCUMULATOR = "21"
