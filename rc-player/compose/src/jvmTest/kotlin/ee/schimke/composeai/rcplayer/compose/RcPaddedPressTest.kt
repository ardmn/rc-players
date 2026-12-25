@file:OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect as ComposeRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.trace.RcTrace
import ee.schimke.composeai.rcplayer.trace.RcTraceRecorder
import java.io.File
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect
import org.jetbrains.skia.Surface

/**
 * A gesture reaches a component's handlers where Compose UI would: within the box the modifier
 * chain has at the handlers' wire position. A padding written after the handlers is inside that box
 * and takes presses; one written before them is outside it and does not
 * (`RC_CONFORMANCE_PUSHBACK.md` §27; `remote-core` tests the whole box either way).
 *
 * Whichever side of the handlers the padding is, a press on the content reaches the ripple in the
 * ripple's own space: this player once appended its handlers after every padding, and with `ripple,
 * click, padding(40)` the wave started 40px up and left of the finger.
 */
val RcPaddedPressTest by testSuite {
  testSuite(
    "a press in the padding reaches the handlers only when the padding is written after them",
  ) {
    for (multiClick in listOf(false, true)) for (paddingFirst in listOf(false, true)) {
      test("multiClick=$multiClick, paddingFirst=$paddingFirst") {
        // In the padding, then on the content.
        for ((press, fires) in
          listOf(Offset(10f, 10f) to !paddingFirst, Offset(PRESS, PRESS) to true)) {
          runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
            val events = mutableListOf<RcPlayerEvent>()
            setContent {
              RcComposePlayer(
                document(multiClick, paddingFirst, ripple = false),
                onEvent = events::add,
              )
            }
            waitForIdle()
            onRoot().performTouchInput {
              down(press)
              up()
            }
            mainClock.advanceTimeBy(1_500)
            assertEquals(
              if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
              events,
              "multiClick=$multiClick paddingFirst=$paddingFirst press=$press",
            )
          }
        }
      }
    }
  }

  /**
   * The flat layout draws a plain clickable itself and gives it a tap target of its own: at the
   * same box as the component's clickable, inside the padding written before the click.
   */
  testSuite("a flattened clickables tap target leaves out the padding before it") {
    for (paddingFirst in listOf(false, true)) {
      test("paddingFirst=$paddingFirst") {
        for ((press, fires) in
          listOf(Offset(10f, 10f) to !paddingFirst, Offset(PRESS, PRESS) to true)) {
          runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
            val events = mutableListOf<RcPlayerEvent>()
            val recorder = RcTraceRecorder()
            RcTrace.recorder = recorder
            try {
              setContent {
                CompositionLocalProvider(
                  LocalRcDeferLayoutAnimations provides true,
                  LocalRcFlattenLayout provides true,
                ) {
                  RcComposePlayer(
                    RcPreparedDocument(
                      inColumn(document(multiClick = false, paddingFirst, ripple = false)),
                    ),
                    onEvent = events::add,
                  )
                }
              }
              waitForIdle()
            } finally {
              RcTrace.recorder = null
            }
            assertTrue(recorder.summary().any { it.name == "rc:drawFlat" }, "not flattened")
            onRoot().performTouchInput {
              down(press)
              up()
            }
            mainClock.advanceTimeBy(1_500)
            assertEquals(
              if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
              events,
              "paddingFirst=$paddingFirst press=$press",
            )
          }
        }
      }
    }
  }

  /**
   * Under inspection the press box is published where a press lands on screen: mapped through an
   * ancestor's scale and cut by an ancestor's clip, as Compose's own hit test maps a press. The
   * content (40..80 inside the 120px box, padding written first) is 80..160 under a 2x scale, and
   * 40..60 high under a clip to the top 60px (the box itself still laid out 120px high).
   */
  test("the published press box follows an ancestors scale and clip") {
    val cases =
      listOf(
        Modifier.graphicsLayer(
          scaleX = 2f,
          scaleY = 2f,
          transformOrigin = TransformOrigin(0f, 0f),
        ) to ComposeRect(80f, 80f, 160f, 160f),
        Modifier.size(SIZE.dp, (SIZE / 2).dp)
          .clipToBounds()
          .wrapContentHeight(Alignment.Top, unbounded = true) to ComposeRect(40f, 40f, 80f, 60f),
      )
    for ((ancestor, expected) in cases) {
      runSkikoComposeUiTest(size = Size(2 * SIZE, 2 * SIZE), density = Density(1f)) {
        val events = mutableListOf<RcPlayerEvent>()
        setContent {
          CompositionLocalProvider(LocalRcInspection provides true) {
            Box(ancestor) {
              RcComposePlayer(
                document(multiClick = false, paddingFirst = true, ripple = false),
                onEvent = events::add,
              )
            }
          }
        }
        waitForIdle()
        val published =
          onAllNodes(SemanticsMatcher.keyIsDefined(RcPressBoundsKey), useUnmergedTree = true)
            .fetchSemanticsNodes()
            .map { it.config[RcPressBoundsKey] }
        assertEquals(listOf(expected), published)
        // Compose's own hit test agrees: a press just inside the published box fires.
        onRoot().performTouchInput {
          down(Offset(expected.right - 2f, expected.bottom - 2f))
          up()
        }
        mainClock.advanceTimeBy(1_500)
        assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)), events)
      }
    }
  }

  test("a long press in the padding reaches the long click handler") {
    runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
      val events = mutableListOf<RcPlayerEvent>()
      setContent {
        RcComposePlayer(
          document(multiClick = true, paddingFirst = false, ripple = false),
          onEvent = events::add,
        )
      }
      waitForIdle()
      onRoot().performTouchInput { down(Offset(10f, 10f)) }
      mainClock.advanceTimeBy(1_500)
      onRoot().performTouchInput { up() }
      mainClock.advanceTimeBy(1_500)
      assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(79)), events)
    }
  }

  testSuite("the ripple starts under the finger wherever the padding is written") {
    for (multiClick in listOf(false, true)) for (paddingFirst in listOf(false, true)) {
      test("multiClick=$multiClick, paddingFirst=$paddingFirst") {
        runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
          setContent { RcComposePlayer(document(multiClick, paddingFirst, ripple = true)) }
          waitForIdle()
          mainClock.autoAdvance = false
          onRoot().performTouchInput { down(Offset(PRESS, PRESS)) }
          mainClock.advanceTimeBy(48)

          // The wave has barely left its origin: the centre of what it has lit is where it started.
          val pixels = onRoot().captureToImage().toPixelMap()
          var x = 0.0
          var y = 0.0
          var lit = 0.0
          for (py in 0 until pixels.height) for (px in 0 until pixels.width) {
            val light = pixels[px, py].red.toDouble()
            x += px * light
            y += py * light
            lit += light
          }
          val where = "multiClick=$multiClick paddingFirst=$paddingFirst"
          assertTrue(lit > 0.0, "no ripple drawn ($where)")
          assertTrue(
            abs(x / lit - PRESS) < 2.0 && abs(y / lit - PRESS) < 2.0,
            "the ripple started at (${x / lit}, ${y / lit}), not under the press at $PRESS ($where)",
          )
          onRoot().performTouchInput { up() }
        }
      }
    }
  }

  /**
   * An offset written before the handlers moves where they are pressed, as it moves what the
   * component draws after it; the padding written before both is outside them.
   */
  testSuite("an offset written before the handlers moves them") {

    // The 100px box is laid out at 0..100; its content, inside 20px of padding, is moved to
    // 60..120.
    val presses =
      listOf(
        Offset(110f, 110f) to true, // the shifted content, past the un-offset box
        Offset(130f, 130f) to false, // past the shifted content
        Offset(30f, 30f) to false, // the un-offset content, where nothing is drawn any more
        Offset(10f, 10f) to false, // the un-offset padding
      )
    for (multiClick in listOf(false, true)) for ((press, fires) in presses) {
      test("multiClick=$multiClick, press at $press") {
        runSkikoComposeUiTest(size = Size(OFFSET_SCENE, OFFSET_SCENE), density = Density(1f)) {
          val events = mutableListOf<RcPlayerEvent>()
          setContent {
            RcComposePlayer(offsetDocument(multiClick, ripple = null), onEvent = events::add)
          }
          waitForIdle()
          onRoot().performTouchInput {
            down(press)
            up()
          }
          mainClock.advanceTimeBy(1_500)
          assertEquals(
            if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
            events,
            "multiClick=$multiClick press=$press",
          )
        }
      }
    }
  }

  testSuite("the ripple starts under the finger on either side of a later offset") {
    for (multiClick in listOf(false, true)) for (rippleFirst in listOf(true, false)) {
      test("multiClick=$multiClick, rippleFirst=$rippleFirst") {
        runSkikoComposeUiTest(size = Size(OFFSET_SCENE, OFFSET_SCENE), density = Density(1f)) {
          setContent { RcComposePlayer(offsetDocument(multiClick, ripple = rippleFirst)) }
          waitForIdle()
          mainClock.autoAdvance = false
          // Inside the ripple's bounds whichever side of the offset it is written.
          onRoot().performTouchInput { down(Offset(PRESS, PRESS)) }
          mainClock.advanceTimeBy(48)
          val pixels = onRoot().captureToImage().toPixelMap()
          var x = 0.0
          var y = 0.0
          var lit = 0.0
          for (py in 0 until pixels.height) for (px in 0 until pixels.width) {
            val light = pixels[px, py].red.toDouble()
            x += px * light
            y += py * light
            lit += light
          }
          val where = "multiClick=$multiClick rippleBeforeOffset=$rippleFirst"
          assertTrue(lit > 0.0, "no ripple drawn ($where)")
          assertTrue(
            abs(x / lit - PRESS) < 2.0 && abs(y / lit - PRESS) < 2.0,
            "the ripple started at (${x / lit}, ${y / lit}), not under the press at $PRESS ($where)",
          )
          onRoot().performTouchInput { up() }
        }
      }
    }
  }

  /**
   * The player lays out in the direction it inherits, and under RTL the chain mirrors: the wire's
   * left and right padding are applied as start and end, and an offset's x runs the other way (as
   * in AndroidX's embedded player; `remote-core` and the View player are physical). A press is
   * physical, so what it is moved by to reach the ripple has to be the padding on the ripple's
   * physical left: the wire's *right* under RTL.
   */
  testSuite("under rtl the ripple starts under the finger past asymmetric padding") {
    for (multiClick in listOf(false, true)) {
      test("multiClick=$multiClick") {
        runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
          setContent { Rtl { RcComposePlayer(asymmetricDocument(multiClick)) } }
          waitForIdle()
          mainClock.autoAdvance = false
          // Left 40 and right 10 on the wire: under RTL the content is at x 10..80.
          val press = Offset(50f, 60f)
          onRoot().performTouchInput { down(press) }
          mainClock.advanceTimeBy(48)
          assertRippleAt(press, "multiClick=$multiClick")
          onRoot().performTouchInput { up() }
        }
      }
    }
  }

  /**
   * The offset is (-40, 40) on the wire, which under RTL moves the box 40 to the right: laid out at
   * 0..100, content at 60..120, as in the LTR test above.
   */
  testSuite("under rtl an offset still moves the handlers with the content") {
    val presses =
      listOf(
        Offset(110f, 110f) to true, // the shifted content, past the un-offset box
        Offset(130f, 130f) to false, // past the shifted content
        Offset(30f, 30f) to false, // the un-offset content, where nothing is drawn any more
      )
    for (multiClick in listOf(false, true)) for ((press, fires) in presses) {
      test("multiClick=$multiClick, press at $press") {
        runSkikoComposeUiTest(size = Size(OFFSET_SCENE, OFFSET_SCENE), density = Density(1f)) {
          val events = mutableListOf<RcPlayerEvent>()
          setContent {
            Rtl {
              RcComposePlayer(
                offsetDocument(multiClick, ripple = null, background = true, shiftX = -40f),
                onEvent = events::add,
              )
            }
          }
          waitForIdle()
          // The background is painted after the offset, so the frame says which way the offset ran:
          // mirrored, the content starts at 60 (what the box's own bounds clip of it is not drawn).
          assertEquals(Offset(60f, 60f), drawnContent().topLeft, "where the content is drawn")
          onRoot().performTouchInput {
            down(press)
            up()
          }
          mainClock.advanceTimeBy(1_500)
          assertEquals(
            if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
            events,
            "multiClick=$multiClick press=$press",
          )
        }
      }
    }
  }

  testSuite("under rtl the ripple starts under the finger on either side of a later offset") {
    for (multiClick in listOf(false, true)) for (rippleFirst in listOf(true, false)) {
      test("multiClick=$multiClick, rippleFirst=$rippleFirst") {
        runSkikoComposeUiTest(size = Size(OFFSET_SCENE, OFFSET_SCENE), density = Density(1f)) {
          setContent {
            Rtl { RcComposePlayer(offsetDocument(multiClick, ripple = rippleFirst, shiftX = -40f)) }
          }
          waitForIdle()
          mainClock.autoAdvance = false
          // Inside the ripple's bounds whichever side of the offset it is written.
          val press = Offset(PRESS, PRESS)
          onRoot().performTouchInput { down(press) }
          mainClock.advanceTimeBy(48)
          assertRippleAt(press, "multiClick=$multiClick rippleBeforeOffset=$rippleFirst")
          onRoot().performTouchInput { up() }
        }
      }
    }
  }

  /**
   * Evidence for `renders/cmp-padded-press/`, written only when `RC_LAYOUT_EVIDENCE_DIR` is set:
   * the box 120ms into a press at (70, 70), with the padding written after the ripple and click and
   * then before them, at 3x. The green ticks surround the press; the grey disc is the ripple's
   * wave.
   */
  test("write padded press evidence") {
    val directory = System.getenv("RC_LAYOUT_EVIDENCE_DIR")?.let(::File) ?: return@test
    directory.mkdirs()
    val side = SIZE.toInt() * EVIDENCE_SCALE
    val surface = Surface.makeRasterN32Premul(side * 2 + EVIDENCE_GAP, side)
    surface.canvas.clear(0xffffffff.toInt())
    listOf(false, true).forEachIndexed { cell, paddingFirst ->
      runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
        setContent { RcComposePlayer(document(multiClick = false, paddingFirst, ripple = true)) }
        waitForIdle()
        mainClock.autoAdvance = false
        onRoot().performTouchInput { down(Offset(PRESS, PRESS)) }
        mainClock.advanceTimeBy(EVIDENCE_MILLIS)
        val pixels = onRoot().captureToImage().toPixelMap()
        val left = cell * (side + EVIDENCE_GAP)
        val paint = Paint()
        for (y in 0 until pixels.height) for (x in 0 until pixels.width) {
          // The wave is a few percent of white over black; stretched so it reads at a glance.
          val light = (pixels[x, y].red * 255 * EVIDENCE_GAIN).toInt().coerceIn(0, 255)
          paint.color = (0xff shl 24) or (light shl 16) or (light shl 8) or light
          surface.canvas.drawRect(
            Rect.makeXYWH(
              (left + x * EVIDENCE_SCALE).toFloat(),
              (y * EVIDENCE_SCALE).toFloat(),
              EVIDENCE_SCALE.toFloat(),
              EVIDENCE_SCALE.toFloat(),
            ),
            paint,
          )
        }
        paint.color = 0xff00c853.toInt()
        val centre = PRESS * EVIDENCE_SCALE
        // Four ticks around the press, open in the middle so the wave's own origin stays visible.
        for (reach in listOf(-EVIDENCE_TICK_END, EVIDENCE_TICK_START)) {
          val length = EVIDENCE_TICK_END - EVIDENCE_TICK_START
          surface.canvas.drawRect(
            Rect.makeXYWH(left + centre + reach, centre - 1f, length, 2f),
            paint,
          )
          surface.canvas.drawRect(
            Rect.makeXYWH(left + centre - 1f, centre + reach, 2f, length),
            paint,
          )
        }
        onRoot().performTouchInput { up() }
      }
    }
    directory
      .resolve("ripple-padding-after-then-before.png")
      .writeBytes(surface.makeImageSnapshot().encodeToData()!!.bytes)
  }
}

/** [document]'s component inside a column, whose content the flat layout can draw. */
private fun inColumn(document: RcDocument): RcDocument {
  val operations = document.operations
  return document.copy(
    operations =
      listOf(operations.first(), RcColumnLayout(5, -1, 1, 1, RcFloatWord.literal(0f))) +
        RcLayoutContent(6) +
        operations.drop(1).dropLast(1) +
        listOf(END, END, END),
  )
}

private const val EVIDENCE_SCALE = 3

private const val EVIDENCE_GAP = 12

private const val EVIDENCE_GAIN = 6f

private const val EVIDENCE_MILLIS = 120L

private const val EVIDENCE_TICK_START = 24f

private const val EVIDENCE_TICK_END = 42f

@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class) private const val SIZE = 120f

@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class) private const val PADDING = 40f

/** Inside the padded content, off its centre so a mirrored or centred origin cannot pass. */
private const val PRESS = 70f

private val END = RcNoArg(RcOpcodes.CONTAINER_END)

private const val OFFSET_SCENE = 160f

private val BLACK =
  RcBackgroundModifier(
    flags = 0,
    colorId = 0,
    reserved1 = 0,
    reserved2 = 0,
    red = RcFloatWord.literal(0f),
    green = RcFloatWord.literal(0f),
    blue = RcFloatWord.literal(0f),
    alpha = RcFloatWord.literal(1f),
    shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
  )

/**
 * A 120 x 120 black box whose padding, 40 left and 10 right on the wire and 20 above and below, is
 * written before its ripple and click.
 */
private fun asymmetricDocument(multiClick: Boolean): RcDocument =
  RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = SIZE.toInt(),
      legacyHeight = SIZE.toInt(),
      modern = false,
    ),
    buildList {
      add(RcRootLayout(1))
      add(RcBoxLayout(2, 20, 1, 4))
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)))
      add(BLACK)
      add(
        RcPaddingModifier(
          RcFloatWord.literal(40f),
          RcFloatWord.literal(20f),
          RcFloatWord.literal(10f),
          RcFloatWord.literal(20f),
        ),
      )
      add(RcRippleModifier)
      add(if (multiClick) RcMultiClickModifier(RcMultiClickType.SINGLE) else RcClickModifier)
      add(RcHostAction(77))
      add(END)
      add(END)
      add(END)
    },
  )

/**
 * A 100 x 100 box on a 160px scene: 20px of padding, then an offset of ([shiftX], 40), then a black
 * [background] if asked for, then the click handlers. [ripple] puts a ripple before the offset
 * (true), after it (false) or nowhere (null). The handlers come after the padding and the offset,
 * so they answer at the padded content, moved.
 */
private fun offsetDocument(
  multiClick: Boolean,
  ripple: Boolean?,
  background: Boolean = false,
  shiftX: Float = 40f,
): RcDocument {
  val inset = RcFloatWord.literal(20f)
  val shift = RcFloatWord.literal(40f)
  return RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = OFFSET_SCENE.toInt(),
      legacyHeight = OFFSET_SCENE.toInt(),
      modern = false,
    ),
    buildList {
      add(RcRootLayout(1))
      add(RcBoxLayout(2, 20, 1, 1))
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)))
      add(RcPaddingModifier(inset, inset, inset, inset))
      if (ripple == true) add(RcRippleModifier)
      add(RcOffsetModifier(RcFloatWord.literal(shiftX), shift))
      if (background) add(BLACK)
      if (ripple == false) add(RcRippleModifier)
      add(if (multiClick) RcMultiClickModifier(RcMultiClickType.SINGLE) else RcClickModifier)
      add(RcHostAction(77))
      add(END)
      add(END)
      add(END)
    },
  )
}

/**
 * A 120 x 120 opaque black box with 40px of padding all round, written before or after its ripple
 * and click handlers. A click sends host action 77; a multi-click's long press, 79.
 */
private fun document(multiClick: Boolean, paddingFirst: Boolean, ripple: Boolean): RcDocument {
  val inset = RcFloatWord.literal(PADDING)
  val padding = RcPaddingModifier(inset, inset, inset, inset)
  return RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = SIZE.toInt(),
      legacyHeight = SIZE.toInt(),
      modern = false,
    ),
    buildList {
      add(RcRootLayout(1))
      add(RcBoxLayout(2, 20, 1, 4))
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)))
      add(
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0f),
          green = RcFloatWord.literal(0f),
          blue = RcFloatWord.literal(0f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
      )
      if (paddingFirst) add(padding)
      if (ripple) add(RcRippleModifier)
      add(if (multiClick) RcMultiClickModifier(RcMultiClickType.SINGLE) else RcClickModifier)
      add(RcHostAction(77))
      add(END)
      if (multiClick) {
        add(RcMultiClickModifier(RcMultiClickType.LONG))
        add(RcHostAction(79))
        add(END)
      }
      if (!paddingFirst) add(padding)
      add(END)
      add(END)
    },
  )
}

@Composable
private fun Rtl(content: @Composable () -> Unit) =
  CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl, content = content)

/** The bounds of the opaque pixels of the frame: a document's black background. */
private fun SkikoComposeUiTest.drawnContent(): androidx.compose.ui.geometry.Rect {
  val pixels = onRoot().captureToImage().toPixelMap()
  var left = pixels.width
  var top = pixels.height
  var right = -1
  var bottom = -1
  for (y in 0 until pixels.height) for (x in 0 until pixels.width) {
    if (pixels[x, y].alpha == 1f) {
      left = minOf(left, x)
      top = minOf(top, y)
      right = maxOf(right, x)
      bottom = maxOf(bottom, y)
    }
  }
  assertTrue(right >= left, "nothing drawn")
  return androidx.compose.ui.geometry.Rect(
    left.toFloat(),
    top.toFloat(),
    right + 1f,
    bottom + 1f,
  )
}

/** The wave has barely left its origin: the centre of what it has lit is where it started. */
private fun SkikoComposeUiTest.assertRippleAt(press: Offset, where: String) {
  val pixels = onRoot().captureToImage().toPixelMap()
  var x = 0.0
  var y = 0.0
  var lit = 0.0
  for (py in 0 until pixels.height) for (px in 0 until pixels.width) {
    val light = pixels[px, py].red.toDouble()
    x += px * light
    y += py * light
    lit += light
  }
  assertTrue(lit > 0.0, "no ripple drawn ($where)")
  assertTrue(
    abs(x / lit - press.x) < 2.0 && abs(y / lit - press.y) < 2.0,
    "the ripple started at (${x / lit}, ${y / lit}), not under the press at $press ($where)",
  )
}
