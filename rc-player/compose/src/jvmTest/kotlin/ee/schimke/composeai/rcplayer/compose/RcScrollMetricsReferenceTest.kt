@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.test.swipeWithVelocity
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.float
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * The reference side of a differential test: the Kotlin player's readouts of a scroll's offset,
 * maximum offset and content length, in points, kept in the JSON the native Swift tests also read.
 * The documents come from `renders/swift-creation/ScrollMetrics.swift.txt` at display scale 2.
 */
val RcScrollMetricsReferenceTest by testSuite {
  test("a paged scroll at rest publishes no offset and the full range") {
    runDocument(PAGED_PATH) { assertReadouts(PAGED, REST) }
  }

  test("a list at rest publishes no offset and the full range") {
    runDocument(LIST_PATH) { assertReadouts(LIST, REST) }
  }

  test("a paged scroll released at rest past half a page settles on the next page") {
    assertPagedRelease(
      distance = pagedDrag(key = PAST_HALF_A_PAGE) * PAGE_PX,
      state = RELEASED_PAST_HALF_A_PAGE,
    )
  }

  test("a paged scroll released at rest short of half a page settles back") {
    assertPagedRelease(
      distance = pagedDrag(key = SHORT_OF_HALF_A_PAGE) * PAGE_PX,
      state = RELEASED_SHORT_OF_HALF_A_PAGE,
    )
  }

  /**
   * A scroll frame that moves the offset leaves the range alone, so it must not re-evaluate the
   * whole document: the player recomposes (and reports its state) only when a published extent
   * changes.
   */
  test("scrolling without changing the range does not invalidate the document") {
    var stateReports = 0
    var playerState: RcPlayerState? = null
    runDocument(
      LIST_PATH,
      onStateChanged = {
        stateReports += 1
        playerState = it
      },
    ) {
      val beforeScroll = stateReports
      drag(
        start = Offset(x = LIST_DRAG_X, y = LIST_DRAG_START_Y),
        towardsTheEnd = TOWARDS_THE_LIST_END,
        distance = LIST_DRAG_PX,
      )
      // The offset readout is re-evaluated only on an invalidation, so the scroll is read from
      // state.
      val offset = requireNotNull(playerState).float(scrollPositionId(LIST_PATH))

      assertNotEquals(0f, offset ?: 0f, "the drag scrolled the list")
      assertEquals(beforeScroll, stateReports, "state reports while scrolling a list")
      assertReadouts(LIST, REST, ignoring = OFFSET)
    }
  }
}

// jvmTest runs in rc-player/compose, two levels below the repository root.
private const val REPO_ROOT = "../.."

// The Swift tests' own fixtures, so both players read the same bytes.
private const val FIXTURES = "$REPO_ROOT/Tests/RcNativePlayerUIKitTests/Fixtures"

private const val PAGED_PATH = "$FIXTURES/scroll-metrics-paged.rc"

@OptIn(ExperimentalTestApi::class) private const val LIST_PATH = "$FIXTURES/scroll-metrics-list.rc"

private const val EXPECTED_PATH = "$FIXTURES/scroll-metrics.expected.json"

// Keys of the shared expected file.
private const val PAGED = "paged"

@OptIn(ExperimentalTestApi::class) private const val LIST = "list"

@OptIn(ExperimentalTestApi::class) private const val REST = "rest"

private const val RELEASED_PAST_HALF_A_PAGE = "releasedPastHalfAPage"

private const val RELEASED_SHORT_OF_HALF_A_PAGE = "releasedShortOfHalfAPage"

/** The paged drag: its start, and release points either side of half a page. */
private const val PAGED_DRAG = "pagedDrag"

@OptIn(ExperimentalTestApi::class) private const val DRAG_START_X = "startX"

@OptIn(ExperimentalTestApi::class) private const val DRAG_Y = "y"

@OptIn(ExperimentalTestApi::class) private const val PAST_HALF_A_PAGE = "pastHalfAPage"

@OptIn(ExperimentalTestApi::class) private const val SHORT_OF_HALF_A_PAGE = "shortOfHalfAPage"

@OptIn(ExperimentalTestApi::class) private const val OFFSET = "offset"

/** The readout names, as each text's prefix and as the expected file's keys. */
private val READOUTS = listOf(OFFSET, "maximumOffset", "contentLength")

/** The fixtures are written at display scale 2. */
private const val PIXELS_PER_POINT = 2f

/** One page of the paged scroll, in points: the pager's width. */
private const val PAGE_PT = 240f

@OptIn(ExperimentalTestApi::class) private const val PAGE_PX = PAGE_PT * PIXELS_PER_POINT

/** Unit directions towards each scroll's end: the pager's content moves left, the list's up. */
private val TOWARDS_THE_PAGED_END = Offset(x = -1f, y = 0f)

@OptIn(ExperimentalTestApi::class) private val TOWARDS_THE_LIST_END = Offset(x = 0f, y = -1f)

/** The list scrolls below its readouts; the drag runs up its middle, within its travel. */
private const val LIST_DRAG_X = 200f

@OptIn(ExperimentalTestApi::class) private const val LIST_DRAG_START_Y = 420f

@OptIn(ExperimentalTestApi::class) private const val LIST_DRAG_PX = 200f

@OptIn(ExperimentalTestApi::class) private const val DRAG_MILLIS = 200L

private val expected: JsonObject =
  Json.parseToJsonElement(File(EXPECTED_PATH).readText()).jsonObject

/**
 * Drags the pager [distance] px, releases it at rest, and compares the settled offset (read from
 * the player's state, in pixels) and the other readouts with [state].
 */
private fun assertPagedRelease(distance: Float, state: String) {
  var playerState: RcPlayerState? = null
  runDocument(path = PAGED_PATH, onStateChanged = { playerState = it }) {
    drag(
      start = Offset(x = pagedDrag(key = DRAG_START_X), y = pagedDrag(key = DRAG_Y)),
      towardsTheEnd = TOWARDS_THE_PAGED_END,
      distance = distance,
    )
    val positionId = scrollPositionId(path = PAGED_PATH)
    val settledState = requireNotNull(playerState)
    val offsetPx =
      requireNotNull(settledState.float(id = positionId)) { "the drag wrote the position" }

    assertEquals(
      expected = expectedReadout(document = PAGED, state = state, readout = OFFSET),
      actual = offsetPx / PIXELS_PER_POINT,
      message = state,
    )
    assertReadouts(document = PAGED, state = state, ignoring = OFFSET)
  }
}

private fun runDocument(
  path: String,
  onStateChanged: ((RcPlayerState) -> Unit)? = null,
  block: SkikoComposeUiTest.() -> Unit,
) {
  val bytes = File(path).readBytes()
  val header = RcDocumentCodec.decode(bytes).header
  runSkikoComposeUiTest(
    size = Size(header.width.toFloat(), header.height.toFloat()),
    density = Density(1f),
  ) {
    setContent {
      // The public player's own path, with the state callback only the internal one takes.
      RcComposePlayerResolved(
        prepared = remember { RcPreparedDocument(RcDocumentCodec.decode(bytes)) },
        modifier = Modifier.fillMaxSize(),
        theme = RcPlayerTheme.System.resolve(),
        namedValues = rememberRcNamedValues(),
        onEvent = {},
        typefaces = RcTypefaceLoader.Default,
        systemColors = { null },
        customComponents = RcCustomComponentRegistry.Empty,
        extensions = RcPlayerExtensions.None,
        onStateChanged = onStateChanged,
      )
    }
    waitForIdle()
    block()
  }
}

/** The variable the document's only scroll keeps its position in. */
private fun scrollPositionId(path: String): Int =
  requireNotNull(
    RcDocumentCodec.decode(File(path).readBytes())
      .operations
      .filterIsInstance<RcScrollModifier>()
      .single()
      .position
      .referencedId,
  )

/**
 * Drags [distance] px from [start] along the unit [towardsTheEnd], releasing at rest; the pointer
 * travels the touch slop further, which the scroll does not consume.
 */
private fun SkikoComposeUiTest.drag(start: Offset, towardsTheEnd: Offset, distance: Float) {
  onRoot().performTouchInput {
    val travel = distance + viewConfiguration.touchSlop
    swipeWithVelocity(
      start = start,
      end = start + towardsTheEnd * travel,
      endVelocity = 0f,
      durationMillis = DRAG_MILLIS,
    )
  }
  waitForIdle()
}

/** The three readouts the document shows, each read from its text's semantics. */
private fun SkikoComposeUiTest.readouts(): Map<String, Float> {
  val texts =
    onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
      .fetchSemanticsNodes()
      .flatMap { node -> node.config.getOrNull(SemanticsProperties.Text).orEmpty() }
      .map { it.text }
  return READOUTS.associateWith { name ->
    val prefix = "$name "
    val shown = texts.filter { it.startsWith(prefix) }
    assertEquals(1, shown.size, "readout '$name' among $texts")
    shown.single().removePrefix(prefix).toFloat()
  }
}

/** The paged drag's [key] value, shared with the Swift replay's drift check. */
private fun pagedDrag(key: String): Float =
  expected.getValue(PAGED_DRAG).jsonObject.getValue(key).jsonPrimitive.float

private fun expectedReadout(document: String, state: String, readout: String): Float =
  expected
    .getValue(document)
    .jsonObject
    .getValue(state)
    .jsonObject
    .getValue(readout)
    .jsonPrimitive
    .float

private fun SkikoComposeUiTest.assertReadouts(
  document: String,
  state: String,
  ignoring: String? = null,
) {
  val want = expected.getValue(document).jsonObject.getValue(state).jsonObject
  val compared = READOUTS - setOfNotNull(ignoring)
  assertEquals(
    compared.associateWith { want.getValue(it).jsonPrimitive.float },
    readouts().filterKeys { it in compared },
    "$document / $state",
  )
}
