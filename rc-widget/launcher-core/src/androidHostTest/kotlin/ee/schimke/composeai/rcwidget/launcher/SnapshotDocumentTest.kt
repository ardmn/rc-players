@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Bundle
import android.util.SizeF
import android.appwidget.AppWidgetManager
import androidx.compose.remote.core.operations.RootContentBehavior
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcwidget.RcWidgetActionIds
import ee.schimke.composeai.rcwidget.RcWidgetCaptureSize
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue
import org.robolectric.RuntimeEnvironment

/** What a picture is made from, on documents written by hand. */
val SnapshotDocumentTest by testSuite {
  robolectricTestSuite<SnapshotDocumentTestContent>(
    "API 35",
    testConfig =
      TestConfig.robolectric {
        sdk = 35
        qualifiers = "w400dp-h800dp-mdpi"
      },
  )
}

internal class SnapshotDocumentTestContent :
  RobolectricTestSuiteContent({
    test("a click area is placed where the scaled document draws it") {
      val snapshot =
        drawSnapshot(
          context,
          RcDocumentCodec.encode(
            doc(
              RcRootContentBehavior(
                scroll = RootContentBehavior.NONE,
                alignment =
                  RootContentBehavior.ALIGNMENT_HORIZONTAL_CENTER or
                    RootContentBehavior.ALIGNMENT_VERTICAL_CENTER,
                sizing = RootContentBehavior.SIZING_SCALE,
                mode = RootContentBehavior.SCALE_FIT,
              ),
              RcTextData(50, "Open the door"),
              RcTextData(51, "door"),
              clickArea(9, 50, 51),
            )
          ),
          300,
          200,
        )
      // 100 × 100 fitted into 300 × 200: twice the size, 50 px in from each side.
      val tap = snapshot.taps.single()
      assertEquals(Rect(70, 20, 150, 60), tap.bounds)
      assertEquals(
        listOf<Any?>(9, "door", "Open the door"),
        listOf(tap.actionId, tap.metadata, tap.label),
      )
      assertSame(snapshot.day, snapshot.night, "one picture when the themes draw alike")
    }

    test("named actions become numeric and keep their text") {
      val taps =
        numericTaps(
          doc(
            RcTextData(50, "open"),
            RcTextData(51, "kitchen"),
            RcHostNamedAction(50, RcHostNamedActionValue.TextValue(51)),
            RcHostNamedAction(50, RcHostNamedActionValue.None),
            RcHostNamedAction(50, RcHostNamedActionValue.IntegerValue(60)),
          )
        )
      val id = RcWidgetActionIds().register("open")
      assertEquals(mapOf(id to "open"), taps.names)
      assertEquals(
        listOf(RcHostMetadataAction(id, 51), RcHostAction(id), RcHostAction(id)),
        taps.document.operations.drop(2),
      )
      assertEquals(1, taps.problems.size)
    }

    test("a named action never takes a number the document uses") {
      val used = RcWidgetActionIds().register("open")
      val taps =
        numericTaps(
          doc(
            RcTextData(50, "open"),
            RcHostAction(used),
            RcHostNamedAction(50, RcHostNamedActionValue.None),
          )
        )
      assertNotEquals(used, taps.names.keys.single())
    }

    test("pictures over the launcher's limit are reduced together") {
      fun picture() =
        Bitmap.createBitmap(400, 700, Bitmap.Config.ARGB_8888).let {
          Snapshot(400, 700, it, it, "", emptyList(), emptyList())
        }
      val one = listOf(picture())
      assertSame(one, fitBitmaps(context, one))
      val fitted = fitBitmaps(context, List(4) { picture() })
      val metrics = context.resources.displayMetrics
      val limit = metrics.widthPixels * metrics.heightPixels * 3 / 2
      val total = fitted.sumOf { it.day.width * it.day.height }
      assertTrue(total in limit * 9 / 10..limit, "$total of $limit")
      assertEquals(listOf(400), fitted.map { it.widthPx }.distinct(), "the slots keep their size")
    }

    test("a widget's sizes are those the launcher lists or its two orientations") {
      val options =
        Bundle().apply {
          putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 100)
          putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 200)
          putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 50)
          putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 90)
        }
      assertEquals(
        listOf(RcWidgetCaptureSize(100, 90), RcWidgetCaptureSize(200, 50)),
        RcWidgetSizing.slotsOf(options),
      )
      options.putParcelableArrayList(
        AppWidgetManager.OPTION_APPWIDGET_SIZES,
        arrayListOf(SizeF(120f, 80f)),
      )
      assertEquals(listOf(RcWidgetCaptureSize(120, 80)), RcWidgetSizing.slotsOf(options))
    }
  })

private val context: Context
  get() = RuntimeEnvironment.getApplication()

private fun doc(vararg operations: RcOperation) =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, legacyCapabilities = 0),
    operations.toList(),
  )

/** 10, 10 to 50, 30. */
private fun clickArea(id: Int, description: Int, metadata: Int) =
  RcClickArea(
    id,
    description,
    RcFloatWord.literal(10f),
    RcFloatWord.literal(10f),
    RcFloatWord.literal(50f),
    RcFloatWord.literal(30f),
    metadata,
  )
