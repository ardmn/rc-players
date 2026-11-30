package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertContentEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

/** Documents of coloured boxes, and the check that both layout paths draw them alike. */
internal object RcFlatLayoutFixture {
  /**
   * A box of [width] x [height] in a red-to-green [red], with [extra] modifiers after its
   * background.
   */
  fun box(
    id: Int,
    red: Float,
    width: Float,
    height: Float,
    extra: List<RcOperation> = emptyList(),
    widthType: Int = RcDimensionType.EXACT,
    /** Modifiers before its size: padding here is outside the box. */
    leading: List<RcOperation> = emptyList(),
  ): List<RcOperation> = buildList {
    add(RcBoxLayout(id, -1, 1, 1))
    addAll(leading)
    add(RcWidthModifier(widthType, RcFloatWord.literal(width)))
    add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height)))
    add(
      RcBackgroundModifier(
        flags = 0,
        colorId = 0,
        reserved1 = 0,
        reserved2 = 0,
        red = RcFloatWord.literal(red),
        green = RcFloatWord.literal(1f - red),
        blue = RcFloatWord.literal(0f),
        alpha = RcFloatWord.literal(1f),
        shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
      ),
    )
    addAll(extra)
    add(RcLayoutContent(id + 1))
    add(end)
    add(end)
  }

  /** [container] filling the width, holding [children]. */
  fun document(
    container: RcOperation,
    children: List<List<RcOperation>>,
    constants: List<RcOperation> = emptyList(),
  ): RcDocument =
    RcDocument(
      // 1.1: a border's width is taken as written (see `borderWidthPixels`).
      RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 120, modern = false),
      constants +
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          container,
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcLayoutContent(4),
        ) +
        children.flatten() +
        listOf(end, end, end, end),
    )

  val end = RcNoArg(RcOpcodes.CONTAINER_END)

  fun assertSameBothWays(
    document: RcDocument,
    width: Int,
    height: Int,
    rtl: Boolean = false,
    unboundedHeight: Boolean = false,
    /** Space beside the player, so a child that overflows it shows. */
    room: Int = 0,
    /** Space below the player, so a child that overflows it downwards shows. */
    roomBelow: Int = 0,
    /** Whether the per-component path must draw something, so the two cannot both be blank. */
    drawsSomething: Boolean = true,
  ) {
    val prepared = RcPreparedDocument(document)
    assertTrue(prepared.plainComponents.isNotEmpty(), "nothing to flatten")
    fun draw(flatten: Boolean): IntArray {
      val scene =
        ImageComposeScene(
          width = width + room,
          height = height + roomBelow,
          density = Density(1f),
        ) {
          CompositionLocalProvider(
            LocalLayoutDirection provides if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
            LocalRcDeferLayoutAnimations provides true,
            LocalRcFlattenLayout provides flatten,
          ) {
            val host =
              if (unboundedHeight) Modifier.wrapContentHeight(unbounded = true) else Modifier
            val size =
              if (roomBelow > 0) Modifier.width(width.dp).height(height.dp)
              else Modifier.width(width.dp)
            Box(host) { RcComposePlayer(prepared, size) }
          }
        }
      try {
        val sceneWidth = width + room
        val sceneHeight = height + roomBelow
        val bitmap = Bitmap().apply { allocN32Pixels(sceneWidth, sceneHeight) }
        check(scene.render(0L).readPixels(bitmap))
        return IntArray(sceneWidth * sceneHeight) {
          bitmap.getColor(it % sceneWidth, it / sceneWidth)
        }
      } finally {
        scene.close()
      }
    }
    val components = draw(flatten = false)
    if (drawsSomething) assertTrue(components.any { it != 0 }, "nothing was drawn")
    assertContentEquals(components, draw(flatten = true))
  }
}
