package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * A host float write the session refuses is rolled back, and the rollback is not itself a host
 * write: an id an expression drove before stays driven (AndroidX pins only what `overrideFloat`
 * wrote, RemoteComposeState.java:314-324).
 */
class RcNativeHostFloatRollbackTest {

  @Test
  fun aRefusedWriteToAnExpressionsIdLeavesTheExpressionDrivingIt() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document()))

    assertFailsWith<IllegalArgumentException> { session.setFloat(SHOWN_NAME, MISSING_BITMAP_ID) }
    val update = session.setFloat(CHOSEN_NAME, SECOND_BITMAP_ID.toFloat())

    assertEquals(listOf(SECOND_BITMAP_ID), update.snapshot.root.drawnImageIds())
  }

  private fun RcNativeNodeSnapshot.drawnImageIds(): List<Int> =
    allDrawCommands().mapNotNull { it.image?.imageId }

  /** Draws the bitmap whose id `shown` holds; `shown` is the expression `chosen + 0`. */
  private fun document() =
    RcDocument(
      HEADER,
      listOf(
        bitmap(FIRST_BITMAP_ID),
        bitmap(SECOND_BITMAP_ID),
        RcFloatConstant(CHOSEN_ID, RcFloatWord.literal(FIRST_BITMAP_ID.toFloat())),
        RcNamedVariable(CHOSEN_ID, RcNamedVariable.FLOAT_TYPE, rcUserName(CHOSEN_NAME)),
        RcFloatExpression(SHOWN_ID, listOf(rcFloatReference(CHOSEN_ID)), animation = null),
        RcNamedVariable(SHOWN_ID, RcNamedVariable.FLOAT_TYPE, rcUserName(SHOWN_NAME)),
        RcRootLayout(ROOT_COMPONENT_ID),
        RcDrawBitmap(
          imageId = SHOWN_ID or DRAW_ID_DEREFERENCE,
          left = RcFloatWord.literal(0f),
          top = RcFloatWord.literal(0f),
          right = RcFloatWord.literal(SIDE),
          bottom = RcFloatWord.literal(SIDE),
          contentDescriptionId = 0,
        ),
        END,
      ),
    )

  private fun bitmap(id: Int) =
    RcBitmapData(
      imageId = id,
      width = 1,
      height = 1,
      type = RcBitmapData.TYPE_RAW8888,
      encoding = RcBitmapData.ENCODING_INLINE,
      data = OPAQUE_RED_PIXEL,
    )

  private companion object {
    val HEADER = RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 40, modern = false)
    val END = RcNoArg(RcOpcodes.CONTAINER_END)
    const val ROOT_COMPONENT_ID = -2

    /** AndroidX `PaintOperation.PTR_DEREFERENCE`: the draw reads its id from this variable. */
    const val DRAW_ID_DEREFERENCE = 0x40000000

    const val CHOSEN_NAME = "chosen"
    const val CHOSEN_ID = 20
    const val SHOWN_NAME = "shown"
    const val SHOWN_ID = 21
    const val FIRST_BITMAP_ID = 40
    const val SECOND_BITMAP_ID = 41

    /** An id no bitmap has, so drawing it is refused ("Missing bitmap"). */
    const val MISSING_BITMAP_ID = 99f

    /** A side that fits the 100 x 40 document. */
    const val SIDE = 20f

    /** One RGBA8888 pixel: red, opaque. */
    val OPAQUE_RED_PIXEL = byteArrayOf(-1, 0, 0, -1)
  }
}
