package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.height
import androidx.compose.ui.geometry.Rect
import kotlin.test.assertEquals
import kotlin.test.assertTrue

internal fun printExercised(scenes: List<Scene>) {
  fun <T : Enum<T>> counts(name: String, all: List<T>, of: (Scene) -> Collection<T>) {
    val counted = scenes.flatMap(of).groupingBy { it }.eachCount()
    println("$name ${all.associateWith { counted[it] ?: 0 }}")
    assertEquals(emptyList(), all.filter { it !in counted }, "$name values never exercised")
  }
  println("scenes ${scenes.size}")
  counts("component", Component.entries) { listOf(it.component) }
  counts("modifier", Step.entries - Step.NONE) { it.chain.filterNotNull() }
  counts("surroundings", Surroundings.entries) { listOf(it.surroundings) }
  counts("point", Point.entries) { listOf(it.point) }
  counts("gesture", Gesture.entries) { listOf(it.gesture) }
  counts("change", Change.entries) { listOf(it.change) }
  println("flatten ${scenes.groupingBy { it.flatten }.eachCount()}")
  println("clicks ${scenes.groupingBy { it.clicks }.eachCount()}")
  val positions =
    scenes
      .flatMap { scene ->
        var clicksBefore = 0
        scene.chain.mapNotNull { step ->
          if (step == null) {
            clicksBefore++
            null
          } else step to clicksBefore
        }
      }
      .toSet()
  println("modifier positions ${positions.size}")
  val cutOff = scenes.count { it.gesture == Gesture.LEAVE_TO_CUT_OFF }
  println("leaves to a cut-off part of the inner box: $cutOff")
  assertTrue(cutOff > 0, "no press leaves for a cut-off part of its inner box")
  assertLeavesOfSmallInnerBoxes(scenes)
  counts("nested clicks laid out flat", Component.entries - Component.TEXT) { scene ->
    if (scene.isLaidOutFlat()) listOf(scene.component) else emptyList()
  }
  val places =
    scenes
      .filter { it.change == Change.BOX_MOVES }
      .groupingBy { if (it.clicksBeforeMove == 0) "before all clicks" else "between clicks" }
      .eachCount()
  println("moving offset $places")
  assertEquals(setOf("before all clicks", "between clicks"), places.keys)
  assertEquals(
    (Step.entries.size - 1) * (MAX_CLICKS + 1),
    positions.size,
    "a modifier never stood in some position",
  )
  assertEquals(setOf(false, true), scenes.map { it.flatten }.toSet())
  assertEquals(setOf(MIN_CLICKS, MAX_CLICKS), scenes.map { it.clicks }.toSet())
}

/**
 * Whether the player itself takes the component with all its clicks for a flat one. A rounded clip
 * can still make a plain component a real layer (`rcFlattens`), so none is counted.
 */
private fun Scene.isLaidOutFlat(): Boolean =
  staysFlat &&
    Step.ROUNDED_CLIP !in chain &&
    componentId(pressed) in RcPreparedDocument(documentFor(this, firstOnly = false)).plainComponents

/** Both sides of each edge that cancels an inner box under 48 px, for touch and mouse. */
private fun assertLeavesOfSmallInnerBoxes(scenes: List<Scene>) {
  fun chosenBox(scene: Scene): Rect? {
    val chosen = scene.chosenClick(scene.downPoint(), scene.clicksAtDown)
    return if (chosen > 0) scene.ownClickBoxes()[chosen] else null
  }
  val small = scenes.filter { scene ->
    chosenBox(scene)?.let { minOf(it.width, it.height) < TOUCH_TARGET } == true
  }
  val gestures =
    listOf(Gesture.LEAVE, Gesture.LEAVE_ONTO_EDGE, Gesture.MOUSE_LEAVE, Gesture.MOUSE_STAYS)
  val ends =
    small
      .filter { it.gesture in gestures }
      .groupingBy { scene ->
        val down = scene.downPoint()
        val end = scene.fingerPath().last()
        val toward = if (end.x < down.x || end.y < down.y) "left or top" else "right or bottom"
        "${scene.gesture} $toward"
      }
      .eachCount()
  println("leaves of an inner box under 48 px: $ends")
  for (gesture in gestures) {
    for (toward in listOf("left or top", "right or bottom")) {
      assertTrue("$gesture $toward" in ends, "no small box: $gesture $toward")
    }
  }
  // The inner box is moved off a small component: past its reach, inside the component's.
  val movedOff = small.count { scene ->
    val end = scene.fingerPath().last()
    val component = scene.componentBox()
    val inner = requireNotNull(chosenBox(scene))
    scene.gesture == Gesture.LEAVE &&
      minOf(component.width, component.height) < TOUCH_TARGET &&
      inner.center != component.center &&
      !component.cancelsAt(end, mouse = false) &&
      inner.cancelsAt(end, mouse = false)
  }
  println("leaves a moved inner box inside a small component's reach: $movedOff")
  assertTrue(movedOff > 0, "no finger between the reach of a moved inner box and its component")
}
