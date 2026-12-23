package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * One depth frame per AndroidX `CoreDocument.performClick` (CoreDocument.java:1882-1906 at
 * 6640f95471fa): host actions, component clicks and click areas; a maximum of `m` nests `m + 1`.
 */
class RcClickReentrancyTest {
  @Test
  fun aTapOnAHostActionRunsOneMoreEventThanTheDefaultLimitThenIsRefused() {
    val host = Host()
    val tap = { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.onEvent = { tap() }

    assertRefused { tap() }

    assertEquals(List(TAP_EVENTS_AT_DEFAULT) { HOST_ACTION_EVENT }, host.events)
  }

  @Test
  fun aMaximumOfZeroRunsOneEventAndRefusesAnyNestedClick() {
    val host = Host(limit = 0)
    val tap = { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.onEvent = { tap() }

    assertRefused { tap() }

    assertEquals(listOf(HOST_ACTION_EVENT), host.events)
  }

  @Test
  fun aTapOnAHostActionWithMetadataRunsOneMoreEventThanTheLimit() {
    val host = Host(limit = SMALL_LIMIT)
    val tap = {
      host.state.executeClick(clickBlock(RcHostMetadataAction(HOST_ACTION, METADATA_ID)))
    }
    host.onEvent = { tap() }

    assertRefused { tap() }

    assertEquals(nestedFrames(SMALL_LIMIT), host.events.size)
    assertTrue(host.events.all { it is RcPlayerEvent.HostActionMetadata }, "events: ${host.events}")
  }

  @Test
  fun aHostNamedActionIsNotCountedSoAHostMayReenterItFreely() {
    val host = Host(limit = SMALL_LIMIT)
    val tap = { host.state.executeClick(clickBlock(NAMED_ACTION)) }
    val reentries = LIMITS_BEFORE_THE_TEST_CAP * nestedFrames(SMALL_LIMIT)
    host.onEvent = { if (host.events.size < reentries) tap() }

    tap()

    assertEquals(reentries, host.events.size)
    assertTrue(host.events.all { it is RcPlayerEvent.HostNamedAction }, "events: ${host.events}")
  }

  @Test
  fun anAccessibilityClickRunsHalfTheEventsOfATapBecauseItsComponentIsAFrame() {
    val host = Host()
    val click = { host.state.performClick(listOf(HOST_ACTION_BLOCK)) }
    host.onEvent = { click() }

    assertRefused { click() }

    assertEquals(A11Y_EVENTS_AT_DEFAULT, host.events.size)
  }

  @Test
  fun anAccessibilityClickOfEveryClickTypeRunsHalfTheEventsOfATap() {
    for (type in RcClickActionType.entries) {
      val host = Host(limit = SMALL_LIMIT)
      val click = { host.state.performClick(listOf(clickBlock(HOST_ACTION_OPERATION, type))) }
      host.onEvent = { click() }

      assertRefused("$type") { click() }

      assertEquals(a11yEvents(SMALL_LIMIT), host.events.size, "$type: events")
    }
  }

  @Test
  fun aLongOrDoubleClickOnAHostActionRunsOneMoreEventThanTheLimit() {
    for (type in listOf(RcClickActionType.LONG, RcClickActionType.DOUBLE)) {
      val host = Host(limit = SMALL_LIMIT)
      val click = { host.state.executeClick(clickBlock(HOST_ACTION_OPERATION, type)) }
      host.onEvent = { click() }

      assertRefused("$type") { click() }

      assertEquals(nestedFrames(SMALL_LIMIT), host.events.size, "$type: events")
    }
  }

  @Test
  fun aPointerTapOnAClickAreaIsNotCountedSoAHostMayReenterItFreely() {
    val host = Host(limit = SMALL_LIMIT)
    val tap = { host.state.executeClickAreasAt(AREA_INSIDE, AREA_INSIDE) }
    val reentries = LIMITS_BEFORE_THE_TEST_CAP * nestedFrames(SMALL_LIMIT)
    host.onEvent = { if (host.events.size < reentries) tap() }

    tap()

    assertEquals(reentries, host.events.size)
  }

  @Test
  fun aPointerTapOnAClickAreaWhoseHostClicksTheAreaByAccessibilityGetsEveryFrame() {
    val host = Host(limit = SMALL_LIMIT)
    host.onEvent = { host.state.executeClickArea(CLICK_AREA) }

    assertRefused {
      host.state.executeClickAreasAt(AREA_INSIDE, AREA_INSIDE)
    }

    assertEquals(1 + nestedFrames(SMALL_LIMIT), host.events.size)
  }

  @Test
  fun anAccessibilityClickOnAClickAreaRunsOneMoreEventThanTheLimit() {
    val host = Host(limit = SMALL_LIMIT)
    val click = { host.state.executeClickArea(CLICK_AREA) }
    host.onEvent = { click() }

    assertRefused { click() }

    assertEquals(nestedFrames(SMALL_LIMIT), host.events.size)
  }

  @Test
  fun aTouchActionOnAHostActionRunsOneMoreEventThanTheLimitForDownUpAndCancel() {
    for (type in RcTouchActionType.entries) {
      val host = Host(limit = SMALL_LIMIT)
      val touch = {
        host.state.executeTouch(RcTouchActionBlock(type, listOf(operation(HOST_ACTION_OPERATION))))
      }
      host.onEvent = { touch() }

      assertRefused("$type") { touch() }

      assertEquals(nestedFrames(SMALL_LIMIT), host.events.size, "$type: events")
    }
  }

  @Test
  fun aTapWhoseHostClicksAgainByAccessibilityGetsEveryOtherFrame() {
    val host = Host()
    host.onEvent = { host.state.performClick(listOf(HOST_ACTION_BLOCK)) }

    assertRefused { host.state.executeClick(HOST_ACTION_BLOCK) }

    assertEquals(TAP_THEN_A11Y_EVENTS_AT_DEFAULT, host.events.size)
  }

  @Test
  fun aClickAreaAndAComponentClickingEachOtherShareOneDepth() {
    val host = Host()
    host.onEvent = {
      if (it == HOST_ACTION_EVENT) host.state.executeClickArea(CLICK_AREA)
      else host.state.performClick(listOf(HOST_ACTION_BLOCK))
    }

    assertRefused { host.state.executeClickArea(CLICK_AREA) }

    val actions = host.events.count { it == HOST_ACTION_EVENT }
    assertEquals(ALTERNATING_EVENTS_PER_KIND_AT_DEFAULT, actions)
    assertEquals(ALTERNATING_EVENTS_PER_KIND_AT_DEFAULT, host.events.size - actions)
    assertEquals(
      HOST_ACTION_EVENT,
      host.events.last(),
      "frame m + 1 is an action; the area after it is refused",
    )
  }

  @Test
  fun aComponentClickWithoutAHostActionInsideAnAreaLoopIsRefusedWhenTheAreasFillTheDepth() {
    val host = Host()
    host.onEvent = {
      host.state.performClick(listOf(VALUE_ONLY_BLOCK))
      host.state.executeClickArea(CLICK_AREA)
    }

    assertRefused { host.state.executeClickArea(CLICK_AREA) }

    assertEquals(nestedFrames(ANDROIDX_MAXIMUM_DEPTH), host.events.size)
    assertEquals(ANDROIDX_MAXIMUM_DEPTH, host.invalidations, "component clicks that ran")
  }

  @Test
  fun aBlockThatChangedAValueInvalidatesOnceEvenWhenItsHostActionIsRefused() {
    val host = Host(limit = 1)
    val firstEvent = 1
    host.onEvent = {
      when (host.events.size) {
        firstEvent -> host.state.executeClick(HOST_ACTION_BLOCK)
        else -> host.state.executeClick(VALUE_THEN_HOST_ACTION_BLOCK)
      }
    }

    assertRefused { host.state.executeClick(HOST_ACTION_BLOCK) }

    assertEquals(VALUE_AFTER_CHANGE, host.state.float(VALUE_ID))
    assertEquals(1, host.invalidations)
  }

  @Test
  fun aPaintRunActionWithAHostActionEmitsNothingAndLeavesTheDepthAlone() {
    val host = Host(limit = SMALL_LIMIT)

    host.state.executeRunAction(listOf(operation(HOST_ACTION_OPERATION)))

    assertEquals(emptyList<RcPlayerEvent>(), host.events)
    val tap = { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.onEvent = { tap() }
    assertRefused { tap() }
    assertEquals(nestedFrames(SMALL_LIMIT), host.events.size)
  }

  @Test
  fun aTapAfterARefusalRunsAgainBecauseTheDepthIsBackToZero() {
    val host = Host(limit = SMALL_LIMIT)
    host.onEvent = { host.state.executeClick(HOST_ACTION_BLOCK) }
    assertRefused { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.events.clear()
    host.onEvent = {}

    host.state.executeClick(HOST_ACTION_BLOCK)

    assertEquals(listOf(HOST_ACTION_EVENT), host.events)
  }

  @Test
  fun aLimitChangedBetweenClicksTakesEffectAtTheNextClick() {
    val host = Host(limit = SMALL_LIMIT)
    val tap = { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.onEvent = { tap() }
    assertRefused { tap() }
    host.events.clear()
    host.state.limitClickReentrancy(LARGER_LIMIT)

    assertRefused { tap() }

    assertEquals(nestedFrames(LARGER_LIMIT), host.events.size)
  }

  @Test
  fun twoStatesCountTheirClicksApart() {
    val other = Host(limit = SMALL_LIMIT)
    val host = Host(limit = SMALL_LIMIT)
    host.onEvent = {
      other.state.executeClick(HOST_ACTION_BLOCK)
      host.state.executeClick(HOST_ACTION_BLOCK)
    }

    assertRefused { host.state.executeClick(HOST_ACTION_BLOCK) }

    assertEquals(nestedFrames(SMALL_LIMIT), host.events.size)
    assertEquals(nestedFrames(SMALL_LIMIT), other.events.size)
  }

  @Test
  fun aPerformedClickRunsItsFeedbackInsideItsLevel() {
    val host = Host(limit = SMALL_LIMIT)
    var feedbacks = 0
    lateinit var click: () -> Unit
    click = { host.state.performClick(listOf(VALUE_ONLY_BLOCK)) { feedbacks++.also { click() } } }

    assertRefused { click() }

    assertEquals(nestedFrames(SMALL_LIMIT), feedbacks)
  }

  @Test
  fun aPerformedClickPlaysItsSoundBeforeItsActionsAndItsHapticAfter() {
    val host = Host()
    val order = mutableListOf<String>()
    host.onEvent = { order += "action" }

    host.state.performClick(
      listOf(HOST_ACTION_BLOCK),
      sound = { order += "sound" },
      haptic = { order += "haptic" },
    )

    assertEquals(listOf("sound", "action", "haptic"), order)
  }

  @Test
  fun aRefusedPerformedClickRunsNoFeedback() {
    val host = Host(limit = LIMIT_REFUSING_THE_SECOND_COMPONENT_CLICK)
    var haptics = 0
    var sounds = 0
    val click = {
      host.state.performClick(
        listOf(HOST_ACTION_BLOCK),
        sound = { sounds++ },
        haptic = { haptics++ },
      )
    }
    host.onEvent = { click() }

    assertRefused { click() }

    assertEquals(0, haptics, "haptics: the refusal leaves every level before its haptic")
    assertEquals(
      a11yEvents(LIMIT_REFUSING_THE_SECOND_COMPONENT_CLICK),
      sounds,
      "sounds: one per click that ran, none refused",
    )
  }

  @Test
  fun aHostEventForwardedFromAnEmbeddedDocumentIsOneCountedLevel() {
    for (event in listOf(HOST_ACTION_EVENT, HOST_ACTION_METADATA_EVENT)) {
      val host = Host(limit = SMALL_LIMIT)
      host.onEvent = { host.state.forwardHostEvent(it) }

      assertRefused("$event") { host.state.forwardHostEvent(event) }

      assertEquals(List(nestedFrames(SMALL_LIMIT)) { event }, host.events, "$event: events")
    }
  }

  @Test
  fun aNamedHostEventForwardedFromAnEmbeddedDocumentIsNotCounted() {
    val host = Host(limit = SMALL_LIMIT)
    val named = RcPlayerEvent.HostNamedAction(NAMED_ACTION_NAME, RcHostActionValue.None)
    val reentries = LIMITS_BEFORE_THE_TEST_CAP * nestedFrames(SMALL_LIMIT)
    host.onEvent = { if (host.events.size < reentries) host.state.forwardHostEvent(it) }

    host.state.forwardHostEvent(named)

    assertEquals(reentries, host.events.size)
  }

  @Test
  fun aNegativeLimitIsRejectedAndKeepsTheLimitInForce() {
    val host = Host(limit = SMALL_LIMIT)

    for (depth in listOf(-1, Int.MIN_VALUE)) {
      assertFailsWith<IllegalArgumentException>("set to $depth") {
        host.state.limitClickReentrancy(depth)
      }
    }

    val tap = { host.state.executeClick(HOST_ACTION_BLOCK) }
    host.onEvent = { tap() }
    assertRefused { tap() }
    assertEquals(nestedFrames(SMALL_LIMIT), host.events.size)
  }

  /** CoreDocumentAccessibility.java:156-177: the failure is reported and the answer is false. */
  @Test
  fun aFailureOfTheOutermostClickIsReportedOnceAndAnswersFalseAndLaterClicksRun() {
    val host = Host(limit = 1)
    val failure = IllegalStateException(INPUT_FAILURE)
    var later = 0

    val failed = host.state.runAccessibilityClick { throw failure }
    val reRan = host.state.runAccessibilityClick { later++ }

    assertEquals(listOf(false, true), listOf(failed, reRan))
    assertEquals(1, later)
    assertEquals(
      listOf<RcPlayerEvent>(RcPlayerEvent.PlaybackFailure(INPUT_FAILURE, failure)),
      host.events,
    )
  }

  @Test
  fun aFailureOfAClickNestedInAnotherIsReportedAndTheEnclosingClickContinues() {
    val host = Host()
    val failure = IllegalStateException(INPUT_FAILURE)
    var laterBlocks = 0
    host.onEvent = {
      if (it == RcPlayerEvent.HostAction(HOST_ACTION)) {
        host.state.runAccessibilityClick { throw failure }
      }
    }

    val answer =
      host.state.runAccessibilityClick {
        host.state.performClick(
          listOf(
            clickBlock(RcHostAction(HOST_ACTION)),
            clickBlock(RcHostAction(SECOND_HOST_ACTION)),
          ),
        )
        laterBlocks++
      }

    assertEquals(true, answer)
    assertEquals(1, laterBlocks)
    assertEquals(
      listOf(
        RcPlayerEvent.HostAction(HOST_ACTION),
        RcPlayerEvent.PlaybackFailure(INPUT_FAILURE, failure),
        RcPlayerEvent.HostAction(SECOND_HOST_ACTION),
      ),
      host.events,
    )
  }

  @Test
  fun anAccessibilityClickThatRanWithoutFailureAnswersTrueAndReportsNothing() {
    val host = Host()
    var ran = 0

    val result = host.state.runAccessibilityClick { ran++ }

    assertEquals(listOf(true, 1), listOf(result, ran))
    assertEquals(emptyList(), host.events)
  }

  @Test
  fun aHostThatThrowsFromTheFailureReportGetsOneReportAndTheNextClickIsReported() {
    val host = Host()
    host.onEvent = { if (it is RcPlayerEvent.PlaybackFailure) error("host") }
    val failure = IllegalStateException(INPUT_FAILURE)

    val first = host.state.runAccessibilityClick { throw failure }
    val second = host.state.runAccessibilityClick { throw failure }

    assertEquals(listOf(false, false), listOf(first, second))
    assertEquals<List<RcPlayerEvent>>(
      List(2) { RcPlayerEvent.PlaybackFailure(INPUT_FAILURE, failure) },
      host.events,
      "one report per failed click: a throwing host does not keep the report flag set",
    )
  }

  /**
   * AndroidX only logs a failed accessibility click and calls no host code
   * (CoreDocumentAccessibility.java:174); the player's report is its one host call, and a host that
   * clicks again from it must not start another report.
   */
  @Test
  fun aHostThatClicksAgainFromEveryEventGetsOneFailureReportAndTheNextClickRuns() {
    val host = Host(limit = 1)
    var clicking = true
    val click = {
      host.state.runAccessibilityClick { host.state.performClick(listOf(HOST_ACTION_BLOCK)) }
    }
    host.onEvent = { if (clicking && host.events.size < EVENT_CAP) click() }

    val outermost = click()
    clicking = false
    val chain = host.events.toList()
    host.events.clear()
    val next = click()

    assertTrue(outermost, "the outermost click ran")
    assertEquals(
      listOf(RcPlayerEvent.HostAction::class, RcPlayerEvent.PlaybackFailure::class),
      chain.map { it::class },
      "the action, then exactly one report",
    )
    assertEquals(ANDROIDX_REFUSAL_MESSAGE, (chain.last() as RcPlayerEvent.PlaybackFailure).reason)
    assertTrue(next, "the next independent click ran")
    assertEquals(listOf(HOST_ACTION_EVENT), host.events)
  }

  @Test
  fun aCancelledClickIsNotAFailure() {
    val host = Host()

    assertFailsWith<CancellationException> {
      host.state.runAccessibilityClick { throw CancellationException() }
    }

    assertEquals(emptyList(), host.events)
  }

  /** A player state whose host events are recorded in [events] and then handed to [onEvent]. */
  private class Host(limit: Int? = null) {
    val events = mutableListOf<RcPlayerEvent>()

    /** How often the state asked its host to redraw. */
    var invalidations = 0
    var onEvent: (RcPlayerEvent) -> Unit = {}
    val state: RcPlayerState =
      RcPlayerState(
        DOCUMENT,
        eventSink = {
          events += it
          onEvent(it)
        },
        onInvalidated = { invalidations++ },
      )

    init {
      if (limit != null) state.limitClickReentrancy(limit)
    }
  }

  /** `CoreDocument.performClick` lets `maximum + 1` frames nest (check before increment, :1883). */
  private fun nestedFrames(maximum: Int) = maximum + 1

  /** An accessibility click enters two frames per cycle: the component's and its host action's. */
  private fun a11yEvents(maximum: Int) = nestedFrames(maximum) / 2

  /**
   * AndroidX throws a plain `RuntimeException` with this text (CoreDocument.java:1883-1884 at
   * 6640f95471fa).
   */
  private fun assertRefused(message: String? = null, action: () -> Unit): RuntimeException {
    val refusal = assertFailsWith<RuntimeException>(message) { action() }

    assertEquals(RuntimeException::class, refusal::class, "$message: type")
    assertEquals(ANDROIDX_REFUSAL_MESSAGE, refusal.message, "$message: message")
    return refusal
  }

  private fun operation(operation: RcOperation) = RcLinkedNode.Operation(operation)

  private fun clickBlock(
    operation: RcOperation,
    type: RcClickActionType = RcClickActionType.CLICK,
  ) = RcClickActionBlock(listOf(operation(operation)), type)

  private companion object {
    const val SMALL_LIMIT = 4

    /** Frames 1 (component) and 2 (its action) run; the component click at frame 3 is refused. */
    const val LIMIT_REFUSING_THE_SECOND_COMPONENT_CLICK = 1

    /** A test stops a host that re-enters from every event after this many limits' worth. */
    const val LIMITS_BEFORE_THE_TEST_CAP = 3
    const val INPUT_FAILURE = "The input failed"

    /** Ends a host that would click again from every event for ever, when the guard fails to. */
    const val EVENT_CAP = 20
    const val LARGER_LIMIT = 6
    const val AREA_INSIDE = 1f
    const val AREA_SIDE = 20f
    const val HOST_ACTION = 73
    const val SECOND_HOST_ACTION = 74
    const val AREA_ID = 55
    const val AREA_DESCRIPTION_ID = 10
    const val METADATA_ID = 11
    const val NAMED_ACTION_NAME_ID = 12
    const val NAMED_ACTION_NAME = "open"
    const val NAMED_ACTION_VALUE_ID = 13
    const val VALUE_ID = 14
    const val VALUE_AFTER_CHANGE = 5f

    /** `MAX_CLICK_REENTRANCY_DEPTH`, CoreDocument.java:1872. */
    const val ANDROIDX_MAXIMUM_DEPTH = 128

    /** CoreDocument.java:1883-1884. */
    const val ANDROIDX_REFUSAL_MESSAGE = "Maximum click re-entrancy depth exceeded"

    /**
     * 129 nested frames, one per event: a host action is one frame (HostActionOperation.java:91).
     */
    const val TAP_EVENTS_AT_DEFAULT = ANDROIDX_MAXIMUM_DEPTH + 1

    /** 129 frames at two per cycle (component + action): 64 events. */
    const val A11Y_EVENTS_AT_DEFAULT = (ANDROIDX_MAXIMUM_DEPTH + 1) / 2

    /** Frames 1, 3, 5 .. 129 are actions: 65 events. */
    const val TAP_THEN_A11Y_EVENTS_AT_DEFAULT = (ANDROIDX_MAXIMUM_DEPTH + 2) / 2

    /** Area frames 1, 4 .. 127 and action frames 3, 6 .. 129: 43 each. */
    const val ALTERNATING_EVENTS_PER_KIND_AT_DEFAULT = (ANDROIDX_MAXIMUM_DEPTH + 1) / 3

    val HOST_ACTION_OPERATION = RcHostAction(HOST_ACTION)
    val HOST_ACTION_EVENT: RcPlayerEvent = RcPlayerEvent.HostAction(HOST_ACTION)
    val HOST_ACTION_METADATA_EVENT: RcPlayerEvent =
      RcPlayerEvent.HostActionMetadata(HOST_ACTION, "metadata")
    val HOST_ACTION_BLOCK =
      RcClickActionBlock(listOf(RcLinkedNode.Operation(HOST_ACTION_OPERATION)))
    val VALUE_ONLY_BLOCK =
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(
            RcValueFloatChangeAction(VALUE_ID, RcFloatWord.literal(VALUE_AFTER_CHANGE)),
          ),
        ),
      )
    val VALUE_THEN_HOST_ACTION_BLOCK =
      RcClickActionBlock(VALUE_ONLY_BLOCK.children + HOST_ACTION_BLOCK.children)
    val NAMED_ACTION =
      RcHostNamedAction(
        NAMED_ACTION_NAME_ID,
        RcHostNamedActionValue.FloatValue(NAMED_ACTION_VALUE_ID),
      )

    val CLICK_AREA =
      RcClickArea(
        id = AREA_ID,
        contentDescriptionId = AREA_DESCRIPTION_ID,
        left = RcFloatWord.literal(0f),
        top = RcFloatWord.literal(0f),
        right = RcFloatWord.literal(AREA_SIDE),
        bottom = RcFloatWord.literal(AREA_SIDE),
        metadataId = METADATA_ID,
      )

    val DOCUMENT =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(
          RcTextData(AREA_DESCRIPTION_ID, "Area"),
          RcTextData(METADATA_ID, "area-metadata"),
          RcTextData(NAMED_ACTION_NAME_ID, NAMED_ACTION_NAME),
          RcFloatConstant(NAMED_ACTION_VALUE_ID, RcFloatWord.literal(1f)),
          CLICK_AREA,
        ),
      )
  }
}
