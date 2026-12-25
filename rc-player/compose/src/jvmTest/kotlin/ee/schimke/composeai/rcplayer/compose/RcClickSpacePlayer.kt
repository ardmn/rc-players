@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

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
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.HOLD_MILLIS
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.release
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

private const val FIRST_FINGER = 0
private const val SECOND_FINGER = 1
private const val VISIBLE = 1
private const val INVISIBLE = 2

internal class Player(val test: SkikoComposeUiTest) {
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

internal fun playing(body: Player.() -> Unit) {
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

internal fun Player.press(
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
internal fun SkikoComposeUiTest.gesture(scene: Scene, afterDown: () -> Unit) {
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

/** Where the second finger moves to, in the scene, if it moves. */
internal fun secondTarget(scene: Scene): Offset? {
  if (!scene.gesture.secondMoves) return null
  // To the right only: the second finger keeps its height.
  val box = scene.ownClickBoxes()[scene.chosenClick(scene.downPoint(), scene.clicksAtDown)]
  val past = box.grownToTouchTarget().right + 1
  return Offset(scene.originOf(scene.pressed).x + past, scene.secondPoint().y)
}
