package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** The native bridge restores both the rendered value and ownership after refusing a frame. */
val RcNativeHostFloatOverrideTest by testSuite {
  test("a refused write to an expressions id leaves the expression driving it") {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))

    assertFailsWith<IllegalArgumentException> {
      session.setFloat(name = SHOWN_NAME, value = MISSING_BITMAP_ID.toFloat())
    }
    val update = session.setFloat(name = CHOSEN_NAME, value = SECOND_BITMAP_ID.toFloat())

    assertEquals(expected = listOf(SECOND_BITMAP_ID), actual = update.snapshot.root.drawnImageIds())
  }

  test("a refused write to an id the host pinned leaves it pinned") {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))
    session.setFloat(name = SHOWN_NAME, value = SECOND_BITMAP_ID.toFloat())

    assertFailsWith<IllegalArgumentException> {
      session.setFloat(name = SHOWN_NAME, value = MISSING_BITMAP_ID.toFloat())
    }
    val update = session.setFloat(name = CHOSEN_NAME, value = FIRST_BITMAP_ID.toFloat())

    assertEquals(expected = listOf(SECOND_BITMAP_ID), actual = update.snapshot.root.drawnImageIds())
  }
}

/** A canvas wide enough for one [BITMAP_SIDE]-sized bitmap. */
private const val DOCUMENT_WIDTH = 100

private const val DOCUMENT_HEIGHT = 40

private val HEADER =
  RcHeader(
    version = RcVersion(major = 1, minor = 0, patch = 0),
    legacyWidth = DOCUMENT_WIDTH,
    legacyHeight = DOCUMENT_HEIGHT,
    modern = false,
  )

private val CONTAINER_END = RcNoArg(opcode = RcOpcodes.CONTAINER_END)

/** The root layout's component id, negative as AndroidX's generated ids are. */
private const val ROOT_COMPONENT_ID = -2

/** Past the ids the player reserves (AndroidX `RemoteComposeState.START_ID` is 42). */
private const val FIRST_DOCUMENT_ID = 60

private const val CHOSEN_NAME = "chosen"

private const val REFERENCE_BITS = 0x7fc00000

private const val DRAW_ID_SHIFT = 30

private const val DRAW_ID_DEREFERENCE = 1 shl DRAW_ID_SHIFT

private const val CHOSEN_ID = FIRST_DOCUMENT_ID

private const val SHOWN_NAME = "shown"

private const val SHOWN_ID = FIRST_DOCUMENT_ID + 1

private const val FIRST_BITMAP_ID = FIRST_DOCUMENT_ID + 2

private const val SECOND_BITMAP_ID = FIRST_DOCUMENT_ID + 3

/** An id no bitmap has, so drawing it is refused ("Missing bitmap"). */
private const val MISSING_BITMAP_ID = FIRST_DOCUMENT_ID + 4

/** The drawn bitmap's side, inside the document. */
private const val BITMAP_SIDE = 20f

/** Each fixture bitmap is one pixel, [OPAQUE_RED_PIXEL]. */
private const val PIXEL_SIDE = 1

/** One RGBA8888 pixel: red, opaque. */
private val OPAQUE_RED_PIXEL = byteArrayOf(0xFF.toByte(), 0, 0, 0xFF.toByte())

private fun RcNativeNodeSnapshot.drawnImageIds(): List<Int> =
  commands.mapNotNull { it.image?.imageId } + children.flatMap { it.drawnImageIds() }

/** Draws the bitmap whose id `shown` holds; `shown` is the expression `chosen + 0`. */
private fun document() =
  RcDocument(
    header = HEADER,
    operations =
      listOf(
        bitmap(FIRST_BITMAP_ID),
        bitmap(SECOND_BITMAP_ID),
        RcFloatConstant(id = CHOSEN_ID, value = RcFloatWord.literal(FIRST_BITMAP_ID.toFloat())),
        RcNamedVariable(
          id = CHOSEN_ID,
          type = RcNamedVariable.FLOAT_TYPE,
          name = RcHostNames.userName(CHOSEN_NAME),
        ),
        RcFloatExpression(
          id = SHOWN_ID,
          expression = listOf(RcFloatWord(REFERENCE_BITS or CHOSEN_ID)),
          animation = null,
        ),
        RcNamedVariable(
          id = SHOWN_ID,
          type = RcNamedVariable.FLOAT_TYPE,
          name = RcHostNames.userName(SHOWN_NAME),
        ),
        RcRootLayout(componentId = ROOT_COMPONENT_ID),
        RcDrawBitmap(
          imageId = SHOWN_ID or DRAW_ID_DEREFERENCE,
          left = RcFloatWord.literal(0f),
          top = RcFloatWord.literal(0f),
          right = RcFloatWord.literal(BITMAP_SIDE),
          bottom = RcFloatWord.literal(BITMAP_SIDE),
          contentDescriptionId = 0,
        ),
        CONTAINER_END,
      ),
  )

private fun bitmap(id: Int) =
  RcBitmapData(
    imageId = id,
    width = PIXEL_SIDE,
    height = PIXEL_SIDE,
    type = RcBitmapData.TYPE_RAW8888,
    encoding = RcBitmapData.ENCODING_INLINE,
    data = OPAQUE_RED_PIXEL,
  )
