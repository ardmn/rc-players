package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ComposeFoundationFlags
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalSoundEffect
import androidx.compose.ui.platform.SoundEffect
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.AREA
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.BOX
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.FIRST_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.HEIGHT
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.NATIVE_COMPONENT
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.SECOND_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.WIDTH
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickableColumn
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.hostWithEmbedded
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.nativeClickDocument
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/**
 * One depth frame per AndroidX `CoreDocument.performClick` (CoreDocument.java:1882-1906 at
 * 6640f95471fa): host actions, component clicks and click areas; a maximum of `m` nests `m + 1`.
 */
@OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalFoundationApi::class,
)
class RcClickReentrancyLimitTest {

  @Test
  fun anAccessibilityClickOfAPlainClickModifierRunsHalfTheFramesAtTheDefaultLimit() {
    val outcome = nestedClicks(ClickPath.CLICKABLE, RcComposeExecutionLimits())

    assertEquals(A11Y_EVENTS_AT_DEFAULT, outcome.ran)
  }

  @Test
  fun anAccessibilityClickOfAComponentRunsHalfTheFramesOfTheLimitOnEveryComponentPath() {
    for (path in COMPONENT_PATHS) {
      val outcome = nestedClicks(path, LIMITS)

      assertEquals(a11yEvents(CONFIGURED_DEPTH), outcome.ran, "$path: events")
    }
  }

  @Test
  fun anAccessibilityClickOfAClickAreaRunsOneEventPerFrameOnEveryAreaAction() {
    for (path in AREA_PATHS) {
      val outcome = nestedClicks(path, LIMITS)

      assertEquals(nestedFrames(CONFIGURED_DEPTH), outcome.ran, "$path: events")
    }
  }

  @Test
  fun aHapticThatClicksAgainIsBoundedByTheLimitOfAMultiClickModifierOnEveryAccessibilityPath() {
    for (path in listOf(ClickPath.MULTI_CLICK, ClickPath.MULTI_LONG_CLICK)) {
      val outcome = nestedClicks(path, LIMITS, Reentry.HAPTIC)

      assertEquals(feedbacksBeforeRefusal(CONFIGURED_DEPTH), outcome.ran, "$path: haptics")
      assertEquals(
        LATER_CLICK_REACTIONS,
        outcome.ranInLaterClick,
        "$path: haptics of the later click",
      )
    }
  }

  /**
   * AndroidX's accessibility handler has no long click (CoreDocumentAccessibility.java:201-202 at
   * 6640f95471fa); the player's is its own extension and counts as the accessibility click does:
   * one frame for the component, then one per host action.
   */
  @Test
  fun anAccessibilityLongClickIsOneFrameOfItsOwnLikeAnAccessibilityClick() {
    val outcome = nestedClicks(ClickPath.MULTI_LONG_CLICK, LIMITS)

    assertEquals(a11yEvents(CONFIGURED_DEPTH), outcome.ran)
    assertEquals(LATER_CLICK_REACTIONS, outcome.ranInLaterClick)
  }

  @Test
  fun aClickSoundThatClicksAgainIsBoundedByTheLimitOnEveryClickableWithSound() {
    for (path in listOf(ClickPath.CLICKABLE, ClickPath.FLAT_TAP)) {
      val outcome = nestedClicks(path, LIMITS, Reentry.SOUND)

      assertEquals(soundsBeforeRefusal(CONFIGURED_DEPTH), outcome.ran, "$path: sounds")
      assertEquals(
        LATER_CLICK_REACTIONS,
        outcome.ranInLaterClick,
        "$path: sounds of the later click",
      )
    }
  }

  @Test
  fun aClickRefusedAtItsEntryPlaysNoSound() {
    val firstClickOnly = 1
    val sounds =
      soundsOfClick(
        reenterFromHost = true,
        soundOnClickEnabled = true,
        limits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1),
      )

    assertEquals(firstClickOnly, sounds)
  }

  @Test
  fun aClickSoundIsSilentWhenComposeSwitchedOffTheSoundOfClicks() {
    val sounds = soundsOfClick(reenterFromHost = false, soundOnClickEnabled = false)

    assertEquals(0, sounds)
  }

  @Test
  fun aHostEventOfAnEmbeddedDocumentIsOneLevelOfTheHostThatForwardsIt() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), 2f * HEIGHT), density = Density(1f)) {
      val reached = mutableListOf<Int>()
      lateinit var hostClick: () -> Boolean
      val failures = mutableListOf<String>()
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides RcEmbeddedDocuments()) {
          ClickPlayer(
            hostWithEmbedded(clickableColumn(RcClickModifier, FIRST_ACTION)),
            executionLimits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1),
            onEvent = {
              if (it is RcPlayerEvent.HostAction) {
                reached += it.actionId
                if (it.actionId == FIRST_ACTION) hostClick()
              }
              if (it is RcPlayerEvent.PlaybackFailure) failures += it.reason
            },
          )
        }
      }
      waitForIdle()
      val clickables =
        onAllNodes(hasClickAction()).fetchSemanticsNodes().sortedBy { it.boundsInRoot.top }
      hostClick = clickAction(clickables.first())

      clickAction(clickables.last())()

      assertEquals(listOf(FIRST_ACTION), reached)
      assertEquals(listOf(ANDROIDX_REFUSAL_MESSAGE), failures)
    }
  }

  @Test
  fun aLimitChangedWithTheInspectorOfAKeptDocumentIsInForceForTheClickItReports() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      val document = clickableColumn(RcClickModifier, FIRST_ACTION)
      var limits by mutableStateOf(LIMITS)
      var inspector by mutableStateOf(RecordingInspector())
      var ran = 0
      setContent {
        CompositionLocalProvider(LocalRcComponentCoordinates provides inspector) {
          ClickPlayer(
            document,
            executionLimits = limits,
            onEvent = {
              if (it is RcPlayerEvent.HostAction) {
                ran++
                inspector.live.last()()
              }
            },
          )
        }
      }
      waitForIdle()
      ran = 0
      val replacement = RecordingInspector()
      replacement.onAdded = { click -> click() }

      limits = RcComposeExecutionLimits(maximumClickReentrancyDepth = 1)
      inspector = replacement
      waitForIdle()

      assertEquals(a11yEvents(1), ran)
    }
  }

  @Test
  fun aRefusedClickLeavesTheLaterClickRunningOnEveryPath() {
    for (path in ClickPath.entries) {
      val outcome = nestedClicks(path, LIMITS)

      assertFalse(outcome.ranToTheCap, "$path: the nested clicks were never refused")
      assertEquals(
        LATER_CLICK_REACTIONS,
        outcome.ranInLaterClick,
        "$path: events of the later click",
      )
    }
  }

  @Test
  fun aPointerPressWhoseHostClicksAgainByAccessibilityGetsEveryOtherFrame() {
    for (path in TapPath.entries) {
      val reached = hostEventsOfTapThenPerformedClicks(path)

      assertEquals(path.expectedActions(), reached, "$path: actions that reached the host")
    }
  }

  @Test
  fun aLimitChangedBetweenClicksTakesEffectAtTheNextClick() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var limits by mutableStateOf(LIMITS)
      var ran = 0
      var reenter = false
      var click: () -> Boolean = { true }
      setContent {
        ClickPlayer(
          clickableColumn(RcClickModifier, FIRST_ACTION),
          executionLimits = limits,
          onEvent = {
            if (it is RcPlayerEvent.HostAction) {
              ran++
              if (reenter) click()
            }
          },
        )
      }
      waitForIdle()
      click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())
      click()
      assertEquals(1, ran)
      ran = 0
      reenter = true

      limits = RcComposeExecutionLimits(maximumClickReentrancyDepth = LARGER_DEPTH)
      waitForIdle()
      click()

      assertEquals(a11yEvents(LARGER_DEPTH), ran)
    }
  }

  @Test
  fun aLimitChangedForAHostReachesItsEmbeddedDocumentAtTheNextClick() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var limits by mutableStateOf(LIMITS)
      var ran = 0
      var click: () -> Boolean = { true }
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides RcEmbeddedDocuments()) {
          ClickPlayer(
            ClickPath.EMBEDDED.document(),
            executionLimits = limits,
            onEvent = {
              if (it is RcPlayerEvent.HostAction) {
                ran++
                click()
              }
            },
          )
        }
      }
      waitForIdle()
      click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())

      limits = RcComposeExecutionLimits(maximumClickReentrancyDepth = LARGER_DEPTH)
      waitForIdle()
      click()

      assertEquals(a11yEvents(LARGER_DEPTH), ran)
    }
  }

  @Test
  fun clicksOfTwoComponentsOfOnePlayerShareOneDepth() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      val reached = mutableListOf<Int>()
      lateinit var actions: List<() -> Boolean>
      setContent {
        ClickPlayer(
          clickableColumn(RcClickModifier, FIRST_ACTION, SECOND_ACTION),
          executionLimits = LIMITS,
          onEvent = {
            if (it is RcPlayerEvent.HostAction) {
              reached += it.actionId
              actions[if (it.actionId == FIRST_ACTION) 1 else 0]()
            }
          },
        )
      }
      waitForIdle()
      actions =
        onAllNodes(hasClickAction())
          .fetchSemanticsNodes()
          .sortedBy { it.boundsInRoot.top }
          .map { clickAction(it) }

      actions.first()()

      assertEquals(
        List(a11yEvents(CONFIGURED_DEPTH)) { if (it % 2 == 0) FIRST_ACTION else SECOND_ACTION },
        reached,
      )
    }
  }

  @Test
  fun twoPlayersCountTheirNestedClicksApart() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), 2f * HEIGHT), density = Density(1f)) {
      val reachedFirst = mutableListOf<Int>()
      val reachedSecond = mutableListOf<Int>()
      lateinit var actions: List<() -> Boolean>
      setContent {
        Column {
          ClickPlayer(
            clickableColumn(RcClickModifier, FIRST_ACTION),
            executionLimits = LIMITS,
            onEvent = {
              if (it is RcPlayerEvent.HostAction) {
                reachedFirst += it.actionId
                actions[1]()
                actions[0]()
              }
            },
          )
          ClickPlayer(
            clickableColumn(RcClickModifier, SECOND_ACTION),
            executionLimits = LIMITS,
            onEvent = { if (it is RcPlayerEvent.HostAction) reachedSecond += it.actionId },
          )
        }
      }
      waitForIdle()
      actions =
        onAllNodes(hasClickAction())
          .fetchSemanticsNodes()
          .sortedBy { it.boundsInRoot.top }
          .map { clickAction(it) }

      actions[0]()

      assertEquals(a11yEvents(CONFIGURED_DEPTH), reachedFirst.size)
      assertEquals(a11yEvents(CONFIGURED_DEPTH), reachedSecond.size)
    }
  }

  @Test
  fun aDocumentAndLimitSwappedInOneRecompositionStartTheNewStateWithTheNewLimit() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      val inspector = RecordingInspector()
      var swapped by mutableStateOf(Swap(clickableColumn(RcClickModifier, FIRST_ACTION), LIMITS))
      var ran = 0
      setContent {
        CompositionLocalProvider(LocalRcComponentCoordinates provides inspector) {
          ClickPlayer(
            swapped.document,
            executionLimits = swapped.limits,
            onEvent = {
              if (it is RcPlayerEvent.HostAction) {
                ran++
                inspector.live.last()()
              }
            },
          )
        }
      }
      waitForIdle()
      val replaced = inspector.live.single()
      ran = 0
      inspector.onAdded = { replacement -> replacement() }

      swapped =
        Swap(
          clickableColumn(RcClickModifier, SECOND_ACTION),
          RcComposeExecutionLimits(maximumClickReentrancyDepth = LARGER_DEPTH),
        )
      waitForIdle()

      assertNotEquals(replaced, inspector.live.single())
      assertEquals(a11yEvents(LARGER_DEPTH), ran)
    }
  }

  @Test
  fun anAccessibilityClickOfAPlainClickModifierPlaysTheClickSoundOnce() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var sounds = 0
      val soundEffect =
        object : SoundEffect {
          override fun playClickSound() {
            sounds++
          }
        }
      setContent {
        CompositionLocalProvider(LocalSoundEffect provides soundEffect) {
          ClickPlayer(
            clickableColumn(RcClickModifier, FIRST_ACTION),
            executionLimits = LIMITS,
            onEvent = {},
          )
        }
      }
      waitForIdle()
      val click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())

      val performed = click()

      assertTrue(performed)
      assertEquals(1, sounds)
    }
  }

  /**
   * Compose plays the sound, then runs onClick (Clickable.kt:1697-1700 at androidx-main
   * 6640f95471fa).
   */
  @Test
  fun anAccessibilityClickOfAPlainClickModifierPlaysTheClickSoundBeforeItsActions() {
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      val order = mutableListOf<String>()
      val soundEffect =
        object : SoundEffect {
          override fun playClickSound() {
            order += "sound"
          }
        }
      setContent {
        CompositionLocalProvider(LocalSoundEffect provides soundEffect) {
          ClickPlayer(
            clickableColumn(RcClickModifier, FIRST_ACTION),
            executionLimits = LIMITS,
            onEvent = { order += "action" },
          )
        }
      }
      waitForIdle()
      val click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())

      val performed = click()

      assertTrue(performed)
      assertEquals(listOf("sound", "action"), order)
    }
  }

  @Test
  fun anAccessibilityClickOfASingleClickModifierGivesHapticFeedbackOnlyWhenItRanToTheEnd() {
    val performed = hapticsOfClick(reenterFromHost = false)
    val withRefusedClick = hapticsOfClick(reenterFromHost = true)

    assertEquals(1, performed)
    assertEquals(a11yEvents(CONFIGURED_DEPTH), withRefusedClick)
  }

  @Test
  fun aNativeSessionClickReachesTheHostOncePerCallAndNeverNests() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(nativeClickDocument()))

    val first = session.click(componentId = NATIVE_COMPONENT)
    val second = session.click(componentId = NATIVE_COMPONENT)

    assertEquals(listOf(FIRST_ACTION), first.events.map { it.actionId })
    assertEquals(listOf(FIRST_ACTION), second.events.map { it.actionId })
  }

  /** A document and the limits a player is given with it. */
  private class Swap(val document: RcDocument, val limits: RcComposeExecutionLimits)

  /**
   * What [nestedClicks] saw: [ran] clicks reached the host, [ranToTheCap] tells that the test's cap
   * ended them (the clicks were never refused), and a later separate click reached the host
   * [ranInLaterClick] times.
   */
  private data class NestedClicks(val ran: Int, val ranToTheCap: Boolean, val ranInLaterClick: Int)

  /** What a click causes that clicks again from inside it. */
  private enum class Reentry {
    /** The host event of a host action. */
    HOST_EVENT,
    /** The haptic feedback of the click. */
    HAPTIC,
    /** The click sound. */
    SOUND,
  }

  /**
   * Runs the one click of [path]; each [reentry] it causes clicks it again from inside, at most
   * [LIMITS_BEFORE_THE_TEST_CAP] limits' worth of times (a click that is not bounded ends there,
   * not in a stack overflow).
   */
  private fun nestedClicks(
    path: ClickPath,
    limits: RcComposeExecutionLimits,
    reentry: Reentry = Reentry.HOST_EVENT,
  ): NestedClicks {
    var outcome: NestedClicks? = null
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var ran = 0
      var wanted = LIMITS_BEFORE_THE_TEST_CAP * nestedFrames(limits.maximumClickReentrancyDepth)
      var click: () -> Boolean = { true }
      val reenter = {
        ran++
        if (ran < wanted) click()
      }
      val inspector = RecordingInspector()
      val haptics =
        object : HapticFeedback {
          override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            if (reentry == Reentry.HAPTIC) reenter()
          }
        }
      val sounds =
        object : SoundEffect {
          override fun playClickSound() {
            if (reentry == Reentry.SOUND) reenter()
          }
        }
      setContent {
        CompositionLocalProvider(
          LocalRcDeferLayoutAnimations provides true,
          LocalRcFlattenLayout provides (path == ClickPath.FLAT_TAP),
          LocalRcComponentCoordinates provides inspector.takeIf { path == ClickPath.INSPECTION },
          LocalRcEmbeddedDocuments provides RcEmbeddedDocuments(),
          LocalHapticFeedback provides haptics,
          LocalSoundEffect provides sounds,
        ) {
          ClickPlayer(
            path.document(),
            executionLimits = limits,
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              val isHostClick =
                it is RcPlayerEvent.HostAction || it is RcPlayerEvent.HostActionMetadata
              if (isHostClick && reentry == Reentry.HOST_EVENT) reenter()
            },
          )
        }
      }
      waitForIdle()
      if (path == ClickPath.FLAT_TAP) {
        assertTrue(BOX in RcPreparedDocument(path.document()).plainComponents, "box not plain")
      }
      click = clickOf(path, inspector)

      click()
      val nested = ran
      val cap = wanted
      ran = 0
      wanted = 1
      click()
      outcome = NestedClicks(ran = nested, ranToTheCap = nested == cap, ranInLaterClick = ran)
    }
    return requireNotNull(outcome)
  }

  /**
   * Presses the one clickable of [path]; the host answers every host event it gets by performing
   * the same node's accessibility click, and so does each of those clicks' events.
   */
  private fun hostEventsOfTapThenPerformedClicks(path: TapPath): List<Int> {
    val reached = mutableListOf<Int>()
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var perform: () -> Boolean = { true }
      setContent {
        CompositionLocalProvider(
          LocalRcDeferLayoutAnimations provides true,
          LocalRcFlattenLayout provides (path == TapPath.FLAT_TAP),
        ) {
          ClickPlayer(
            path.document(),
            executionLimits = LIMITS,
            modifier = Modifier.fillMaxSize(),
            onEvent = {
              val actionId =
                when (it) {
                  is RcPlayerEvent.HostAction -> it.actionId
                  is RcPlayerEvent.HostActionMetadata -> it.actionId
                  else -> null
                }
              if (actionId != null) {
                reached += actionId
                perform()
              }
            },
          )
        }
      }
      waitForIdle()
      perform = accessibilityClickOf(path)

      press(path)
    }
    return reached
  }

  /** Haptic feedback given by one accessibility click of a single-click modifier. */
  private fun hapticsOfClick(reenterFromHost: Boolean): Int {
    var haptics = 0
    runSkikoComposeUiTest(size = Size(WIDTH.toFloat(), HEIGHT.toFloat()), density = Density(1f)) {
      var click: () -> Boolean = { true }
      val feedback =
        object : HapticFeedback {
          override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            haptics++
          }
        }
      setContent {
        CompositionLocalProvider(LocalHapticFeedback provides feedback) {
          ClickPlayer(
            ClickPath.MULTI_CLICK.document(),
            executionLimits = LIMITS,
            onEvent = { if (reenterFromHost && it is RcPlayerEvent.HostAction) click() },
          )
        }
      }
      waitForIdle()
      click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())

      assertTrue(click(), "answer of the outermost click")
    }
    return haptics
  }

  /**
   * Click sounds played by one accessibility click of a plain click modifier, with Compose's
   * `isInteractionSoundEffectOnClickEnabled` flag as [soundOnClickEnabled].
   */
  private fun soundsOfClick(
    reenterFromHost: Boolean,
    soundOnClickEnabled: Boolean,
    limits: RcComposeExecutionLimits = LIMITS,
  ): Int {
    var sounds = 0
    val flagBefore = ComposeFoundationFlags.isInteractionSoundEffectOnClickEnabled
    ComposeFoundationFlags.isInteractionSoundEffectOnClickEnabled = soundOnClickEnabled
    try {
      runSkikoComposeUiTest(
        size = Size(WIDTH.toFloat(), HEIGHT.toFloat()),
        density = Density(1f),
      ) {
        var click: () -> Boolean = { true }
        val soundEffect =
          object : SoundEffect {
            override fun playClickSound() {
              sounds++
            }
          }
        setContent {
          CompositionLocalProvider(LocalSoundEffect provides soundEffect) {
            ClickPlayer(
              ClickPath.CLICKABLE.document(),
              executionLimits = limits,
              onEvent = { if (reenterFromHost && it is RcPlayerEvent.HostAction) click() },
            )
          }
        }
        waitForIdle()
        click = clickAction(onNode(hasClickAction()).fetchSemanticsNode())

        assertTrue(click(), "answer of the outermost click")
      }
    } finally {
      ComposeFoundationFlags.isInteractionSoundEffectOnClickEnabled = flagBefore
    }
    return sounds
  }

  /**
   * A press is no frame (RemoteComposePlayer.kt:191, CoreDocument.java:1816-1825 at 6640f95471fa).
   */
  private fun TapPath.expectedActions(): List<Int> =
    when (this) {
      TapPath.CLICK_AREA -> List(1 + nestedFrames(CONFIGURED_DEPTH)) { AREA }
      TapPath.DOUBLE_TAP ->
        listOf(SECOND_ACTION) + List(tapThenA11yEvents(CONFIGURED_DEPTH) - 1) { FIRST_ACTION }
      TapPath.TOUCH_DOWN ->
        listOf(FIRST_ACTION) + List(tapThenA11yEvents(CONFIGURED_DEPTH) - 1) { SECOND_ACTION }
      else -> List(tapThenA11yEvents(CONFIGURED_DEPTH)) { FIRST_ACTION }
    }

  /**
   * A press enters one frame, its host action; then each accessibility click two, the action
   * second. The double press and the touch-down press reach the host with another action than the
   * accessibility clicks after them, which click the single click and the click modifier.
   */
  private fun tapThenA11yEvents(maximum: Int) = (nestedFrames(maximum) + 1) / 2

  /**
   * Feedback that clicks again keeps one component frame per click open, so the k-th click's host
   * action runs at depth k: it is refused when k > [maximum], before that click's own feedback.
   */
  private fun feedbacksBeforeRefusal(maximum: Int) = maximum

  /** The sound comes before the actions, so the k-th click plays it at depth k <= maximum + 1. */
  private fun soundsBeforeRefusal(maximum: Int) = nestedFrames(maximum)

  private companion object {
    /**
     * What the click after a refused one causes: its one reaction, since a refusal ends no input.
     */
    const val LATER_CLICK_REACTIONS = 1

    /** 129 frames at two per cycle (component, then host action): 64 events. */
    const val A11Y_EVENTS_AT_DEFAULT = (ANDROIDX_MAXIMUM_CLICK_DEPTH + 1) / 2

    val COMPONENT_PATHS =
      listOf(
        ClickPath.CLICKABLE,
        ClickPath.MULTI_CLICK,
        ClickPath.INSPECTION,
        ClickPath.FLAT_TAP,
        ClickPath.EMBEDDED,
      )
    val AREA_PATHS = listOf(ClickPath.CLICK_AREA, ClickPath.CLICK_AREA_CUSTOM_ACTION)
    const val CONFIGURED_DEPTH = 4
    const val LARGER_DEPTH = 6
    val LIMITS = RcComposeExecutionLimits(maximumClickReentrancyDepth = CONFIGURED_DEPTH)
  }
}
