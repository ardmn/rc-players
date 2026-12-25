@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.ExperimentalTestApi
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

private const val RANDOM_SCENES = 6_000

internal class PressResults(val scenes: Int, val failures: Map<String, List<String>>)

/** Every press scene played once, each failure filed under one rule. */
internal fun playPresses(): PressResults {
  val scenes = space(RANDOM_SCENES * scale)
  printExercised(scenes)
  val failures = mutableMapOf<String, MutableSet<String>>()
  playing {
    for (scene in scenes) {
      val failure = check(scene) ?: continue
      // The failure belongs to the simplest scene that already has it: a plain tap, then the
      // gesture without the change.
      val plain = scene.copy(gesture = Gesture.TAP, change = Change.NONE)
      val plainFailure = if (plain == scene) failure else check(plain)
      val still = scene.copy(change = Change.NONE)
      val stillFailure = if (plainFailure != null || still == scene) plainFailure else check(still)
      val shown = stillFailure ?: failure
      val gesture = if (stillFailure != null) still.gesture else scene.gesture
      val rule =
        when {
          plainFailure != null -> if (plainFailure.ownerDiffers) "S1" else "S2"
          stillFailure == null && scene.change == Change.BOX_MOVES -> "S4"
          stillFailure == null && scene.change != Change.NONE -> "S5"
          gesture == Gesture.HOLD -> "S5"
          gesture == Gesture.MOUSE || gesture == Gesture.DOUBLE_TAP ->
            if (shown.ownerDiffers) "S1" else "S2"
          else -> "S3"
        }
      failures.getOrPut(rule, ::mutableSetOf).add((plainFailure ?: shown).message)
    }
  }
  return PressResults(scenes.size, failures.mapValues { it.value.toList() })
}

private class Failure(val ownerDiffers: Boolean, val message: String)

private fun Player.check(scene: Scene): Failure? {
  val reference = press(scene, firstOnly = true)
  // Whether the first finger's press survives the change is asked of that finger alone.
  val alone =
    if (scene.gesture.secondFinger && scene.change != Change.NONE)
      press(scene.copy(gesture = Gesture.TAP), firstOnly = true)
    else null
  val expected = expected(scene, reference, alone)
  val actual = press(scene, firstOnly = false)
  if (actual == expected) return null

  val own =
    (0 until scene.components).flatMap { c -> (0 until scene.clicks).map { handler(c, it) } }
  fun List<RcPlayerEvent>.others() = filter { it.id() % REPLACED !in own }
  fun List<RcPlayerEvent>.takenByComponent() = any { it.id() % REPLACED in own }
  val ownerDiffers =
    expected.others() != actual.others() || expected.takenByComponent() != actual.takenByComponent()
  return Failure(
    ownerDiffers,
    "$scene down=${scene.downPoint()} boxes=${scene.clickBoxes()} " +
      "firstOnly=${reference.ids()} expected=${expected.ids()} actual=${actual.ids()}",
  )
}

/** S2 to S5 applied to what the same scene, change included, does with only the first CLICK. */
private fun expected(
  scene: Scene,
  reference: List<RcPlayerEvent>,
  alone: List<RcPlayerEvent>?,
): List<RcPlayerEvent> {
  val moved = scene.change == Change.BOX_MOVES
  return reference.flatMap { event ->
    val actionId = event.id() % REPLACED
    val component = actionId / HANDLERS
    if (actionId != handler(component, 0)) return@flatMap listOf(event)
    val firstSurvives = alone?.any { it.id() % REPLACED == actionId } != false
    val press = pressOn(scene, component, firstSurvives)
    // A finger landing after the change chooses in the new document and the moved layout.
    val chosen =
      if (press.downBeforeChange) {
        scene.chosenClick(press.path.first(), scene.clicksAtDown)
      } else {
        scene.chosenClick(press.path.first(), scene.clicksAfterChange, moved)
      }
    // The press keeps its click by index; a document without that index runs nothing (S5).
    if (chosen >= scene.clicksAfterChange) return@flatMap emptyList()
    // Later moves are judged where the box is now (S4), neither clamped nor cut (S3).
    val box = scene.ownClickBoxes(moved = moved)[chosen]
    // A move of 0 px is rest.
    val moves = press.path.zipWithNext().filter { (from, to) -> from != to }.map { it.second }
    val left = chosen > 0 && moves.any { box.cancelsAt(it, scene.gesture.mouse) }
    val newIds = if (scene.change.replacesAction(chosen, scene.clicks)) REPLACED else 0
    if (left) emptyList() else hostActions(handler(component, chosen) + newIds)
  }
}

private class Press(val downBeforeChange: Boolean, val path: List<Offset>)

/**
 * The finger that presses [component], with its path in the component's coordinates: the first, or
 * the second when the first is not on the component or its press does not survive.
 */
private fun pressOn(scene: Scene, component: Int, firstSurvives: Boolean): Press {
  val origin = scene.originOf(component)
  val first = scene.fingerPath().map { it + scene.originOf(scene.pressed) - origin }
  val second = scene.secondPoint() - origin
  val secondPresses =
    scene.gesture.secondFinger &&
      // A component under 48 px takes a finger in its touch target too.
      !(firstSurvives && scene.componentBox().grownToTouchTarget().holds(first.first())) &&
      scene
        .componentBox(moved = scene.change == Change.BOX_MOVES)
        .grownToTouchTarget()
        .holds(second)
  if (!secondPresses) return Press(downBeforeChange = true, first)
  val path = listOfNotNull(second, secondTarget(scene)?.minus(origin))
  return Press(downBeforeChange = false, path)
}

/** A click without a point: every click where the first alone ran. */
internal fun everyClick(scene: Scene, reference: List<RcPlayerEvent>): List<RcPlayerEvent> =
  reference.flatMap { event ->
    val component = event.id() / HANDLERS
    if (event.id() != handler(component, 0)) listOf(event)
    else (scene.clicks - 1 downTo 0).flatMap { hostActions(handler(component, it)) }
  }

internal fun RcPlayerEvent.id(): Int = (this as RcPlayerEvent.HostAction).actionId

internal fun List<RcPlayerEvent>.ids(): List<Int> = map { it.id() }
