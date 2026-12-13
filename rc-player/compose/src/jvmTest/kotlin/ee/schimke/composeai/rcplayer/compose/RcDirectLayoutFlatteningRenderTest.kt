package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

@OptIn(ExperimentalComposeUiApi::class, ExperimentalRcPlayerApi::class)
class RcDirectLayoutFlatteningRenderTest {
  @Test
  fun textInputKeepsItsOffsetWithDirectChildren() {
    assertChildPosition(RcTextInputLayout(CONTAINER_ID, -1, TEXT_ID, emptyList()), offset = 15)
  }

  @Test
  fun boxKeepsItsOffsetWithDirectChildren() {
    assertChildPosition(box(CONTAINER_ID), offset = 15)
  }

  @Test
  fun plainContainersWithDirectChildrenCanStillFlatten() {
    assertChildPosition(RcTextInputLayout(CONTAINER_ID, -1, TEXT_ID, emptyList()), offset = 0)
    assertChildPosition(box(CONTAINER_ID), offset = 0)
  }

  private fun assertChildPosition(container: RcOperation, offset: Int) {
    val prepared = preparedDocument(container, offset)
    // The ancestor must be able to flatten, even when its child needs its own component.
    assertTrue(ANCESTOR_CONTENT_ID in prepared.plainComponents)
    if (offset == 0) assertTrue(CONTAINER_ID in prepared.plainComponents)
    for (flatten in listOf(false, true)) {
      val scene =
        ImageComposeScene(WIDTH, HEIGHT, density = Density(1f)) {
          CompositionLocalProvider(
            LocalRcDeferLayoutAnimations provides true,
            LocalRcFlattenLayout provides flatten,
          ) {
            RcComposePlayer(prepared)
          }
        }
      try {
        val bitmap = Bitmap().apply { allocN32Pixels(WIDTH, HEIGHT) }
        assertTrue(scene.render(0L).readPixels(bitmap))
        val scanline = CHILD_HEIGHT.toInt() / 2
        val redPixels =
          (0 until WIDTH).filter { x -> bitmap.getColor(x, scanline) == 0xffff0000.toInt() }
        assertEquals(
          (offset until offset + CHILD_WIDTH).toList(),
          redPixels,
          "${container::class.simpleName}, flatten=$flatten",
        )
      } finally {
        scene.close()
      }
    }
  }

  private fun preparedDocument(container: RcOperation, offset: Int): RcPreparedDocument {
    val reference = checkNotNull(javaClass.getResource("/rc-fixtures/TextInputLayout-160x100.rc"))
    val header = RcDocumentCodec.decode(reference.readBytes()).header
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val operations = buildList {
      add(RcTextData(TEXT_ID, "field"))
      add(RcRootLayout(1))
      add(box(2))
      add(RcLayoutContent(ANCESTOR_CONTENT_ID))
      add(container)
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(CONTAINER_WIDTH)))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(CONTAINER_HEIGHT)))
      if (offset != 0)
        add(RcOffsetModifier(RcFloatWord.literal(offset.toFloat()), RcFloatWord.literal(0f)))
      add(box(4))
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(CHILD_WIDTH.toFloat())))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(CHILD_HEIGHT)))
      add(
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(1f),
          green = RcFloatWord.literal(0f),
          blue = RcFloatWord.literal(0f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
      )
      addAll(listOf(end, end, end, end, end))
    }
    val bytes = RcDocumentCodec.encode(RcDocument(header, operations))
    return RcPreparedDocument(RcDocumentCodec.decode(bytes))
  }

  private fun box(componentId: Int) =
    RcBoxLayout(componentId, -1, RcBoxLayout.START, RcBoxLayout.TOP)

  private companion object {
    const val CONTAINER_ID = 3
    const val ANCESTOR_CONTENT_ID = 5
    const val TEXT_ID = 70
    const val WIDTH = 100
    const val HEIGHT = 30
    const val CONTAINER_WIDTH = 50f
    const val CONTAINER_HEIGHT = 20f
    const val CHILD_WIDTH = 10
    const val CHILD_HEIGHT = 10f
  }
}
