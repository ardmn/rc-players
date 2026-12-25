package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * "One tap runs one CLICK" over the whole space, each rule of the spec (S1-S8) against a small pure
 * model and against the same scene with only the first CLICK.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
class RcClickSpaceTest : RcClickSpaceModel() {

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

  private class PressResults(val scenes: Int, val failures: Map<String, List<String>>)

  /** Every press scene played once, each failure filed under one rule. */
  private fun playPresses(): PressResults {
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
        val stillFailure =
          if (plainFailure != null || still == scene) plainFailure else check(still)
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
      expected.others() != actual.others() ||
        expected.takenByComponent() != actual.takenByComponent()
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
   * The finger that presses [component], with its path in the component's coordinates: the first,
   * or the second when the first is not on the component or its press does not survive.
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

  /** Where the second finger moves to, in the scene, if it moves. */
  private fun secondTarget(scene: Scene): Offset? {
    if (!scene.gesture.secondMoves) return null
    // To the right only: the second finger keeps its height.
    val box = scene.ownClickBoxes()[scene.chosenClick(scene.downPoint(), scene.clicksAtDown)]
    val past = box.grownToTouchTarget().right + 1
    return Offset(scene.originOf(scene.pressed).x + past, scene.secondPoint().y)
  }

  /** A click without a point: every click where the first alone ran. */
  private fun everyClick(scene: Scene, reference: List<RcPlayerEvent>): List<RcPlayerEvent> =
    reference.flatMap { event ->
      val component = event.id() / HANDLERS
      if (event.id() != handler(component, 0)) listOf(event)
      else (scene.clicks - 1 downTo 0).flatMap { hostActions(handler(component, it)) }
    }

  private inner class Player(val test: SkikoComposeUiTest) {
    var generation by mutableStateOf(0)
    // By reference, so an equal document still recomposes the player (`Change.SAME_DOCUMENT`).
    var document by mutableStateOf<RcDocument?>(null, referentialEqualityPolicy())
    var hosted by mutableStateOf(false)
    var listening by mutableStateOf(false)
    val values = mutableStateMapOf<String, RcNamedValue>()
    val events = mutableListOf<RcPlayerEvent>()
    val haptics = mutableListOf<HapticFeedbackType>()
    val registered = mutableMapOf<Int, MutableList<() -> Unit>>()
    var flatten by mutableStateOf(false)
    var deferAnimations by mutableStateOf(false)
    var scroll = ScrollState(initial = 0)

    /** A fresh player for [scene]. */
    fun show(scene: Scene, shown: RcDocument, flattened: Boolean = scene.flatten) {
      values.clear()
      if (scene.change == Change.BOX_MOVES) values[MOVE_NAME] = RcNamedValue.FloatValue(0f)
      if (scene.change == Change.HIDDEN) values[VISIBILITY_NAME] = RcNamedValue.Integer(VISIBLE)
      registered.clear()
      scroll = ScrollState(initial = 0)
      flatten = flattened
      deferAnimations = scene.flatten
      document = shown
      generation++
      test.waitForIdle()
      events.clear()
      haptics.clear()
    }
  }

  private fun playing(body: Player.() -> Unit) {
    runSkikoComposeUiTest(size = Size(SCENE_SIDE, SCENE_SIDE), density = Density(1f)) {
      val player = Player(this)
      val listener =
        object : RcComponentCoordinatesListener {
          override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) = Unit

          override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
            player.registered.getOrPut(componentId, ::mutableListOf).add(click)
          }

          override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
            player.registered[componentId]?.remove(click)
          }
        }
      val recorder =
        object : HapticFeedback {
          override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            player.haptics.add(hapticFeedbackType)
          }
        }
      setContent {
        key(player.generation) {
          CompositionLocalProvider(
            LocalRcFlattenLayout provides player.flatten,
            LocalRcDeferLayoutAnimations provides player.deferAnimations,
            LocalRcComponentCoordinates provides listener.takeIf { player.listening },
            LocalHapticFeedback provides recorder,
          ) {
            val document = player.document
            if (document != null) {
              val content =
                @Composable {
                  RcComposePlayer(
                    document,
                    Modifier.size(SCENE_SIDE.dp),
                    namedValues = player.values,
                    onEvent = { player.events.add(it) },
                  )
                }
              if (player.hosted) {
                Column(Modifier.size(SCENE_SIDE.dp).verticalScroll(player.scroll)) {
                  content()
                  Spacer(Modifier.height(SCENE_SIDE.dp))
                }
              } else {
                content()
              }
            }
          }
        }
      }
      player.body()
    }
  }

  private fun Player.press(
    scene: Scene,
    firstOnly: Boolean,
    flatten: Boolean = scene.flatten,
  ): List<RcPlayerEvent> {
    show(scene, documentFor(scene, firstOnly), flatten)
    test.gesture(scene) { change(scene, firstOnly) }
    test.waitForIdle()
    return events.toList()
  }

  private fun Player.change(scene: Scene, firstOnly: Boolean) {
    when (scene.change) {
      Change.NONE -> return
      Change.BOX_MOVES ->
        for (step in 1..MOVE_STEPS) {
          values[MOVE_NAME] = RcNamedValue.FloatValue(step * MOVE_STEP)
          test.waitForIdle()
        }
      Change.HIDDEN -> values[VISIBILITY_NAME] = RcNamedValue.Integer(INVISIBLE)
      else -> document = documentFor(scene, firstOnly, after = true)
    }
    test.waitForIdle()
  }

  /** Plays the scene's gesture; [afterDown] runs once, with the first finger down. */
  private fun SkikoComposeUiTest.gesture(scene: Scene, afterDown: () -> Unit) {
    val path = scene.fingerPath().map { it + scene.originOf(scene.pressed) }
    val down = path.first()
    if (scene.gesture.mouse) {
      onRoot().performMouseInput {
        moveTo(down)
        press()
      }
      afterDown()
      onRoot().performMouseInput {
        path.drop(1).forEach { moveTo(it) }
        release()
        // A cursor left inside would clash with the next scene's touch.
        exit()
      }
      return
    }
    onRoot().performTouchInput { down(FIRST_FINGER, down) }
    afterDown()
    if (scene.gesture.secondFinger) {
      val target = secondTarget(scene)
      onRoot().performTouchInput {
        down(SECOND_FINGER, scene.secondPoint())
        if (target != null) moveTo(SECOND_FINGER, target)
        up(if (scene.gesture.firstUpFirst) FIRST_FINGER else SECOND_FINGER)
        up(if (scene.gesture.firstUpFirst) SECOND_FINGER else FIRST_FINGER)
      }
      return
    }
    if (scene.gesture == Gesture.HOLD) mainClock.advanceTimeBy(HOLD_MILLIS)
    onRoot().performTouchInput {
      path.drop(1).forEach { moveTo(FIRST_FINGER, it) }
      up(FIRST_FINGER)
      if (scene.gesture == Gesture.DOUBLE_TAP) {
        down(FIRST_FINGER, down)
        up(FIRST_FINGER)
      }
    }
  }

  /** The events of every way to click without a point, each way on a fresh player. */
  private fun Player.pointless(
    scene: Scene,
    firstOnly: Boolean,
  ): Map<String, List<RcPlayerEvent>> {
    val document = documentFor(scene, firstOnly)
    val results = mutableMapOf<String, List<RcPlayerEvent>>()
    fun record(way: String, click: () -> Unit) {
      show(scene, document)
      click()
      test.waitForIdle()
      results[way] = events.toList()
    }
    show(scene, document)
    val nodes = test.onAllNodes(hasClickAction()).fetchSemanticsNodes().size
    for (node in 0 until nodes) {
      record("accessibility node $node") {
        test.onAllNodes(hasClickAction())[node].performSemanticsAction(SemanticsActions.OnClick)
      }
      record("Enter on node $node") {
        test.onAllNodes(hasClickAction())[node].requestFocus()
        test.onAllNodes(hasClickAction())[node].performKeyInput { pressKey(Key.Enter) }
      }
    }
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document))
    for (component in 0 until scene.components) {
      val componentId = COMPONENT_ID + component * HANDLERS
      // A host listener switches flattening off, so only this way has one.
      listening = true
      record("host listener $component") { registered[componentId]?.toList()?.forEach { it() } }
      listening = false
      results["snapshot $component"] =
        session.click(componentId = componentId).events.map {
          RcPlayerEvent.HostAction(it.actionId)
        }
    }
    return results
  }

  private data class SideEffects(
    val touchActions: List<RcPlayerEvent>,
    val hostScroll: Int,
    val haptics: List<HapticFeedbackType>,
    val semantics: List<String>,
    val restingPixels: Int,
    val pressedPixels: Int,
  ) {
    fun differences(actual: SideEffects): List<String> =
      listOf(
          Triple("TOUCH actions", touchActions, actual.touchActions),
          Triple("host scroll", hostScroll, actual.hostScroll),
          Triple("haptics", haptics, actual.haptics),
          Triple("semantics and focus stops", semantics, actual.semantics),
          Triple("pixels at rest", restingPixels, actual.restingPixels),
          Triple("ripple pixels", pressedPixels, actual.pressedPixels),
        )
        .filter { it.second != it.third }
        .map { "${it.first}: expected=${it.second} actual=${it.third}" }
  }

  private fun Player.sideEffects(scene: Scene, firstOnly: Boolean): SideEffects {
    hosted = true
    show(scene, documentFor(scene, firstOnly, ripple = true))
    val semantics =
      test.onAllNodes(hasClickAction()).fetchSemanticsNodes().map {
        "${it.boundsInRoot} role=${it.config.getOrNull(SemanticsProperties.Role)} " +
          "focusable=${it.config.getOrNull(SemanticsProperties.Focused) != null}"
      }
    val resting = test.pixels()
    var pressed = resting
    test.mainClock.autoAdvance = false
    test.gesture(scene) {
      test.mainClock.advanceTimeBy(RIPPLE_MILLIS)
      pressed = test.pixels()
    }
    test.mainClock.advanceTimeBy(SETTLE_MILLIS)
    test.mainClock.autoAdvance = true
    test.waitForIdle()
    val result =
      SideEffects(
        events.filter { it.id() == TOUCH_HANDLER },
        scroll.value,
        haptics.toList(),
        semantics,
        resting,
        pressed,
      )
    hosted = false
    return result
  }

  private fun SkikoComposeUiTest.pixels(): Int {
    val map = onRoot().captureToImage().toPixelMap()
    return map.buffer.contentHashCode()
  }

  private fun printExercised(scenes: List<Scene>) {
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
   * Whether the player itself takes the component with all its clicks for a flat one. A rounded
   * clip can still make a plain component a real layer (`rcFlattens`), so none is counted.
   */
  private fun Scene.isLaidOutFlat(): Boolean =
    staysFlat &&
      Step.ROUNDED_CLIP !in chain &&
      componentId(pressed) in
        RcPreparedDocument(documentFor(this, firstOnly = false)).plainComponents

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

  private fun RcPlayerEvent.id(): Int = (this as RcPlayerEvent.HostAction).actionId

  private fun List<RcPlayerEvent>.ids(): List<Int> = map { it.id() }

  private val pressResults: PressResults
    get() = cachedPresses ?: playPresses().also { cachedPresses = it }

  private companion object {
    const val RANDOM_SCENES = 6_000
    const val POINTLESS_SCENES = 120
    const val FEEDBACK_SCENES = 150
    const val ONE_CLICK_SCENES = 200
    const val LISTED = 20

    const val FIRST_FINGER = 0
    const val SECOND_FINGER = 1
    const val RIPPLE_MILLIS = 100L
    const val VISIBLE = 1
    const val INVISIBLE = 2

    /** `-Drc.clickspace.scale=N` (or `RC_CLICKSPACE_SCALE`) multiplies the random scenes. */
    val scale: Int =
      (System.getProperty("rc.clickspace.scale") ?: System.getenv("RC_CLICKSPACE_SCALE"))?.toInt()
        ?: 1

    var cachedPresses: PressResults? = null
  }
}
