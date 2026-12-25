@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.test.ExperimentalTestApi
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import kotlin.random.Random
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlin.time.Duration.Companion.minutes

/**
 * "One tap runs one CLICK" over the whole space, each rule of the spec (S1-S8) against a small pure
 * model and against the same scene with only the first CLICK.
 */
val RcClickSpaceTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = true, timeout = 10.minutes)) {
    val presses = testFixture { playPresses() }

    test("a press belongs to the component only where its first click takes it") {
      assertRule(presses(), "S1")
    }

    test("the first finger chooses the innermost click that holds it") {
      assertRule(presses(), "S2")
    }

    test("the chosen click runs once unless the first finger left its box") {
      assertRule(presses(), "S3")
    }

    test("a box that moves away from a resting finger does not cancel") {
      assertRule(presses(), "S4")
    }

    test("whether a press clicks at all is as with the first click alone") {
      assertRule(presses(), "S5")
    }

    test("a click without a point runs every click last written first") {
      val failures = mutableListOf<String>()
      val random = Random(SEED)
      val scenes =
        // A text component has no child, so those pairs give no scene.
        (0 until POINTLESS_SCENES * scale).mapNotNull { index ->
          scene(
            random,
            mapOf(
              Dimension.COMPONENT to index % Component.entries.size,
              Dimension.SURROUNDINGS to index / Component.entries.size % Surroundings.entries.size,
              Dimension.CHANGE to Change.NONE.ordinal,
            ),
          )
        }
      playing {
        for (scene in scenes) {
          val reference = pointless(scene, firstOnly = true)
          val actual = pointless(scene, firstOnly = false)
          val expected = reference.mapValues { (_, events) -> everyClick(scene, events) }
          for (way in expected.keys + actual.keys) {
            if (expected[way] != actual[way]) {
              failures +=
                "$scene way=$way expected=${expected[way]?.ids()} actual=${actual[way]?.ids()}"
            }
          }
        }
      }
      report("S6", failures, scenes.size)
    }

    test("feedback semantics and touch actions are as with the first click alone") {
      val failures = mutableListOf<String>()
      val random = Random(SEED)
      val scenes =
        List(FEEDBACK_SCENES * scale) { index ->
          requireNotNull(
            scene(
              random,
              mapOf(
                Dimension.COMPONENT to index % Component.entries.size,
                Dimension.GESTURE to index % Gesture.entries.size,
                Dimension.CHANGE to Change.NONE.ordinal,
              ),
            ),
          ) {
            "no scene $index"
          }
        }
      var ripples = 0
      playing {
        for (scene in scenes) {
          val reference = sideEffects(scene, firstOnly = true)
          val actual = sideEffects(scene, firstOnly = false)
          if (reference.pressedPixels != reference.restingPixels) ripples++
          reference.differences(actual).forEach { failures += "$scene $it" }
        }
      }
      assertTrue(ripples > 0, "no scene drew a ripple")
      report("S7", failures, scenes.size)
    }

    /**
     * Only the part of S8 the spec alone states: one CLICK runs once inside its component, else
     * never.
     */
    test("a component with one click runs it once inside its box and not outside") {
      val failures = mutableListOf<String>()
      val random = Random(SEED)
      val scenes =
        (0 until ONE_CLICK_SCENES * scale).mapNotNull { index ->
          val drawn =
            requireNotNull(
              scene(
                random,
                mapOf(
                  Dimension.COMPONENT to index % Component.entries.size,
                  Dimension.SURROUNDINGS to Surroundings.ALONE.ordinal,
                  Dimension.GESTURE to Gesture.TAP.ordinal,
                  Dimension.CHANGE to Change.NONE.ordinal,
                  Dimension.POINT to index % Point.entries.size,
                ),
              ),
            ) {
              "no scene $index"
            }
          // With fewer clicks a fractional padding may stand elsewhere.
          drawn.copy(clicks = 1, pointBox = 0).takeIf { it.isValid }
        }
      playing {
        for (scene in scenes) {
          val down = scene.downPoint()
          // A component under 48 px also takes a press inside its touch target (S2).
          val taken = scene.componentBox().grownToTouchTarget().holds(down)
          val expected = if (taken) hostActions(handler(0, 0)) else emptyList()
          val actual = press(scene, firstOnly = false).filter { it.id() != TOUCH_HANDLER }
          if (actual != expected) {
            failures += "$scene at $down expected=${expected.ids()} actual=${actual.ids()}"
          }
        }
      }
      report("S8", failures, scenes.size)
    }
  }

private fun assertRule(results: PressResults, rule: String) {
  report(rule, results.failures[rule].orEmpty(), results.scenes)
}

private fun report(rule: String, failures: List<String>, scenes: Int) {
  println("$rule: ${failures.size} failures in $scenes scenes")
  if (failures.isNotEmpty()) {
    fail(
      "$rule: ${failures.size} failures in $scenes scenes, first $LISTED:\n" +
        failures.take(LISTED).joinToString("\n"),
    )
  }
}

private const val POINTLESS_SCENES = 120
private const val FEEDBACK_SCENES = 150
private const val ONE_CLICK_SCENES = 200
private const val LISTED = 20
