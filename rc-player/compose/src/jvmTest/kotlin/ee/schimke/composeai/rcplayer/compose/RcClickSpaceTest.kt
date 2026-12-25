package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.test.ExperimentalTestApi
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * "One tap runs one CLICK" over the whole space, each rule of the spec (S1-S8) against a small pure
 * model and against the same scene with only the first CLICK.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
class RcClickSpaceTest {

  @Test fun aPressBelongsToTheComponentOnlyWhereItsFirstClickTakesIt() = assertRule("S1")

  @Test fun theFirstFingerChoosesTheInnermostClickThatHoldsIt() = assertRule("S2")

  @Test fun theChosenClickRunsOnceUnlessTheFirstFingerLeftItsBox() = assertRule("S3")

  @Test fun aBoxThatMovesAwayFromARestingFingerDoesNotCancel() = assertRule("S4")

  @Test fun whetherAPressClicksAtAllIsAsWithTheFirstClickAlone() = assertRule("S5")

  @Test
  fun aClickWithoutAPointRunsEveryClickLastWrittenFirst() {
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

  @Test
  fun feedbackSemanticsAndTouchActionsAreAsWithTheFirstClickAlone() {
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
  @Test
  fun aComponentWithOneClickRunsItOnceInsideItsBoxAndNotOutside() {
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

  private fun assertRule(rule: String) {
    val results = pressResults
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

  private val pressResults: PressResults
    get() = cachedPresses ?: playPresses().also { cachedPresses = it }

  private companion object {
    const val POINTLESS_SCENES = 120
    const val FEEDBACK_SCENES = 150
    const val ONE_CLICK_SCENES = 200
    const val LISTED = 20

    var cachedPresses: PressResults? = null
  }
}
