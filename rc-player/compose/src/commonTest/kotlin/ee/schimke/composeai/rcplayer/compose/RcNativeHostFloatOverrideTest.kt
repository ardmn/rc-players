package ee.schimke.composeai.rcplayer.compose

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
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * A host float pins an expression's id until cleared; a refused write's rollback pins nothing
 * (AndroidX remote-core RemoteComposeState.java: `overrideFloat` :314-324, `clearFloatOverride`
 * :492).
 */
class RcNativeHostFloatOverrideTest {

  @Test
  fun aRefusedWriteToAnExpressionsIdLeavesTheExpressionDrivingIt() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))

    assertFailsWith<IllegalArgumentException> {
      session.setFloat(name = SHOWN_NAME, value = MISSING_BITMAP_ID.toFloat())
    }
    val update = session.setFloat(name = CHOSEN_NAME, value = SECOND_BITMAP_ID.toFloat())

    assertEquals(expected = listOf(SECOND_BITMAP_ID), actual = update.snapshot.root.drawnImageIds())
  }

  @Test
  fun aRefusedWriteToAnIdTheHostPinnedLeavesItPinned() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))
    session.setFloat(name = SHOWN_NAME, value = SECOND_BITMAP_ID.toFloat())

    assertFailsWith<IllegalArgumentException> {
      session.setFloat(name = SHOWN_NAME, value = MISSING_BITMAP_ID.toFloat())
    }
    val update = session.setFloat(name = CHOSEN_NAME, value = FIRST_BITMAP_ID.toFloat())

    assertEquals(expected = listOf(SECOND_BITMAP_ID), actual = update.snapshot.root.drawnImageIds())
  }

  @Test
  fun clearingTheHostsValueLetsTheExpressionDriveTheIdAgain() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))
    session.setFloat(name = SHOWN_NAME, value = SECOND_BITMAP_ID.toFloat())

    val update = session.clearNamedValue(SHOWN_NAME)

    assertTrue(update.accepted)
    assertEquals(expected = listOf(FIRST_BITMAP_ID), actual = update.snapshot.root.drawnImageIds())
  }

  /** No host can set an image name, so none can clear one either (Swift returns false too). */
  @Test
  fun clearingAnImageNameIsRefused() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))

    val update = session.clearNamedValue(IMAGE_NAME)

    assertFalse(update.accepted)
  }

  private fun RcNativeNodeSnapshot.drawnImageIds(): List<Int> =
    allDrawCommands().mapNotNull { it.image?.imageId }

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
            expression = listOf(rcFloatReference(CHOSEN_ID)),
            animation = null,
          ),
          RcNamedVariable(
            id = SHOWN_ID,
            type = RcNamedVariable.FLOAT_TYPE,
            name = RcHostNames.userName(SHOWN_NAME),
          ),
          RcNamedVariable(
            id = FIRST_BITMAP_ID,
            type = RcNamedVariable.IMAGE_TYPE,
            name = RcHostNames.userName(IMAGE_NAME),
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

  private companion object {
    /** A canvas wide enough for one [BITMAP_SIDE]-sized bitmap. */
    const val DOCUMENT_WIDTH = 100
    const val DOCUMENT_HEIGHT = 40
    val HEADER =
      RcHeader(
        version = RcVersion(major = 1, minor = 0, patch = 0),
        legacyWidth = DOCUMENT_WIDTH,
        legacyHeight = DOCUMENT_HEIGHT,
        modern = false,
      )
    val CONTAINER_END = RcNoArg(opcode = RcOpcodes.CONTAINER_END)

    /** The root layout's component id, negative as AndroidX's generated ids are. */
    const val ROOT_COMPONENT_ID = -2

    /** Past the ids the player reserves (AndroidX `RemoteComposeState.START_ID` is 42). */
    const val FIRST_DOCUMENT_ID = 60
    const val CHOSEN_NAME = "chosen"
    const val CHOSEN_ID = FIRST_DOCUMENT_ID
    const val SHOWN_NAME = "shown"
    const val IMAGE_NAME = "picture"
    const val SHOWN_ID = FIRST_DOCUMENT_ID + 1
    const val FIRST_BITMAP_ID = FIRST_DOCUMENT_ID + 2
    const val SECOND_BITMAP_ID = FIRST_DOCUMENT_ID + 3

    /** An id no bitmap has, so drawing it is refused ("Missing bitmap"). */
    const val MISSING_BITMAP_ID = FIRST_DOCUMENT_ID + 4

    /** The drawn bitmap's side, inside the document. */
    const val BITMAP_SIDE = 20f

    /** Each fixture bitmap is one pixel, [OPAQUE_RED_PIXEL]. */
    const val PIXEL_SIDE = 1

    /** One RGBA8888 pixel: red, opaque. */
    val OPAQUE_RED_PIXEL = byteArrayOf(0xFF.toByte(), 0, 0, 0xFF.toByte())
  }
}
