package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.FIRST_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.HEIGHT
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.SECOND_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.WIDTH
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickBlock
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickableColumn
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickableColumnOf
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * Every accessibility click catches its own failure, as AndroidX
 * (CoreDocumentAccessibility.java:156-177).
 */
@OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalFoundationApi::class,
)
class RcClickRefusalTest {
  @Test
  fun aRefusedNestedClickIsReportedByItsOwnEntryAndEveryEnclosingLevelRunsItsNextHostAction() {
    for (path in listOf(ClickPath.CLICKABLE, ClickPath.INSPECTION)) {
      for (limit in LIMITS) {
        val outcome = clickWhoseFirstHostActionClicksAgain(path, limit)

        val levels = a11yEvents(limit)
        val first = RcPlayerEvent.HostAction(FIRST_ACTION)
        val second = RcPlayerEvent.HostAction(SECOND_ACTION)
        val failures = outcome.events.filterIsInstance<RcPlayerEvent.PlaybackFailure>()
        assertEquals(List(levels) { first }, outcome.events.take(levels), "$path/$limit: before")
        assertEquals(
          List(levels) { second },
          outcome.events.takeLast(levels),
          "$path/$limit: after",
        )
        assertEquals(1, failures.size, "$path/$limit: one report")
        assertEquals(ANDROIDX_REFUSAL_MESSAGE, failures.single().reason, "$path/$limit: reason")
        assertEquals(2 * levels + 1, outcome.events.size, "$path/$limit: nothing else")
        if (path != ClickPath.INSPECTION) {
          assertTrue(outcome.answer, "$path/$limit: the outermost click was not refused")
        }
      }
    }
  }

  @Test
  fun aSiblingClickRefusedFromAHostActionAnswersFalseAndTheClickThatRanItContinues() {
    val events = mutableListOf<RcPlayerEvent>()
    var siblingAnswer: Boolean? = null
    var firstBoxAnswer = false
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var clickSibling: () -> Boolean = { true }
      setContent {
        CompositionLocalProvider(LocalRcDeferLayoutAnimations provides true) {
          ClickPlayer(
            TWO_ACTION_BOX_AND_SIBLING_BOX,
            executionLimits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1),
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              events += it
              if (it == RcPlayerEvent.HostAction(FIRST_ACTION)) siblingAnswer = clickSibling()
            },
          )
        }
      }
      waitForIdle()
      val boxes = onAllNodes(hasClickAction())
      clickSibling = clickAction(boxes[1].fetchSemanticsNode())

      firstBoxAnswer = clickAction(boxes[0].fetchSemanticsNode())()
    }

    assertEquals(false, siblingAnswer, "answer of the refused sibling click")
    assertTrue(firstBoxAnswer, "answer of the first box click")
    assertEquals(
      listOf(
        RcPlayerEvent.HostAction::class,
        RcPlayerEvent.PlaybackFailure::class,
        RcPlayerEvent.HostAction::class,
      ),
      events.map { it::class },
    )
    assertEquals(RcPlayerEvent.HostAction(SECOND_ACTION), events.last())
  }

  /**
   * AndroidX only logs a failed accessibility click (CoreDocumentAccessibility.java:174); the
   * player's one report is its call into host code, and a host that clicks again from it gets no
   * second report.
   */
  @Test
  fun aHostThatClicksAgainFromItsFailureReportGetsOneReportAndTheNextClickRuns() {
    for (path in listOf(ClickPath.CLICKABLE, ClickPath.INSPECTION)) {
      val outcome = clickWhoseEventsClickAgain(path)

      assertEquals(
        listOf(RcPlayerEvent.HostAction::class, RcPlayerEvent.PlaybackFailure::class),
        outcome.chain.map { it::class },
        "$path: the action, then one report",
      )
      assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(FIRST_ACTION)), outcome.next)
    }
  }

  /**
   * The press is no level (CoreDocument.java:1816-1825); the level its host action enters is the
   * one that is refused, and the refusal leaves the press's input handler.
   */
  @Test
  fun aRefusedPointerTapEscapesItsInputHandlerAndRunsNoHostAction() {
    val events = mutableListOf<RcPlayerEvent>()
    var refusal: Throwable? = null
    var answer = false
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcDeferLayoutAnimations provides true) {
          ClickPlayer(
            TWO_HOST_ACTIONS,
            executionLimits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1),
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              events += it
              if (events.size == 1)
                refusal = runCatching { press(TapPath.CLICKABLE) }.exceptionOrNull()
            },
          )
        }
      }
      waitForIdle()

      answer = accessibilityClickOf(TapPath.CLICKABLE)()
    }

    assertIs<RuntimeException>(refusal, "the press inside the accessibility click")
    assertEquals(ANDROIDX_REFUSAL_MESSAGE, refusal?.message)
    assertTrue(answer, "the accessibility click answer")
    assertEquals<List<RcPlayerEvent>>(
      listOf(RcPlayerEvent.HostAction(FIRST_ACTION), RcPlayerEvent.HostAction(SECOND_ACTION)),
      events,
    )
  }

  /** What the host saw and what the outermost click answered. */
  private class RefusedClick(val events: List<RcPlayerEvent>, val answer: Boolean)

  /** What the host saw in the chain of clicks from its failure report, then in a later click. */
  private class ChainAndNextClick(val chain: List<RcPlayerEvent>, val next: List<RcPlayerEvent>)

  /**
   * Performs the outermost click of [path] on a component of one host action, with the host
   * clicking again from every event while [reclicking] is set; then performs one more click.
   */
  private fun clickWhoseEventsClickAgain(path: ClickPath): ChainAndNextClick {
    val events = mutableListOf<RcPlayerEvent>()
    var reclicking = true
    var again: () -> Boolean = { true }
    var chain = emptyList<RcPlayerEvent>()
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      val inspector = RecordingInspector()
      setContent {
        CompositionLocalProvider(
          LocalRcDeferLayoutAnimations provides true,
          LocalRcComponentCoordinates provides inspector.takeIf { path == ClickPath.INSPECTION },
        ) {
          ClickPlayer(
            ONE_HOST_ACTION,
            executionLimits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1),
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              events += it
              if (reclicking && events.size < LIMITS_BEFORE_THE_TEST_CAP * nestedFrames(1)) again()
            },
          )
        }
      }
      waitForIdle()
      again = clickOf(path, inspector)

      again()
      reclicking = false
      chain = events.toList()
      events.clear()
      again()
    }
    return ChainAndNextClick(chain, events)
  }

  /**
   * Performs the outermost click of [path] on a component of two host actions; the host answers the
   * first by clicking the same node again.
   */
  private fun clickWhoseFirstHostActionClicksAgain(path: ClickPath, limit: Int): RefusedClick {
    val events = mutableListOf<RcPlayerEvent>()
    var answer = false
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var again: () -> Boolean = { true }
      val inspector = RecordingInspector()
      setContent {
        CompositionLocalProvider(
          LocalRcDeferLayoutAnimations provides true,
          LocalRcComponentCoordinates provides inspector.takeIf { path == ClickPath.INSPECTION },
        ) {
          ClickPlayer(
            TWO_HOST_ACTIONS,
            executionLimits = RcComposeExecutionLimits(maximumClickReentrancyDepth = limit),
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              events += it
              if (it == RcPlayerEvent.HostAction(FIRST_ACTION)) again()
            },
          )
        }
      }
      waitForIdle()
      again = clickOf(path, inspector)

      answer = again()
    }
    return RefusedClick(events, answer)
  }

  private companion object {
    /** One nested level and a deeper one, so a level that continues is seen at both. */
    val LIMITS = listOf(1, 4)

    val ONE_HOST_ACTION: RcDocument = clickableColumn(RcClickModifier, FIRST_ACTION)

    val TWO_HOST_ACTIONS: RcDocument =
      clickableColumnOf(
        clickBlock(RcClickModifier, FIRST_ACTION) + clickBlock(RcClickModifier, SECOND_ACTION),
      )

    /** A box of two host actions and a second box of one, both in the one player state. */
    val TWO_ACTION_BOX_AND_SIBLING_BOX: RcDocument =
      clickableColumnOf(
        clickBlock(RcClickModifier, FIRST_ACTION) + clickBlock(RcClickModifier, SECOND_ACTION),
        clickBlock(RcClickModifier, SIBLING_ACTION),
      )

    /**
     * The click of the sibling box, distinct from both host actions: the host never reacts to it.
     */
    const val SIBLING_ACTION = SECOND_ACTION + 1
  }
}
