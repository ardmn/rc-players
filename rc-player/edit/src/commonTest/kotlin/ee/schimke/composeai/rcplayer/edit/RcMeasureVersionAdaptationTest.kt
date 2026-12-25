package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [adaptTo] declares the measure version (`FEATURE_MEASURE_VERSION`, header key 17) the target lays
 * a document out with when the document declares none, and never changes one it declares.
 */
val RcMeasureVersionAdaptationTest by testSuite {
  test("each target has the measure version its player lays out with") {
    assertEquals(5, RcTargetProfiles.ANDROIDX.measureVersion)
    assertEquals(5, RcTargetProfiles.ANDROIDX_VIEW.measureVersion)
    assertEquals(5, RcTargetProfiles.ANDROIDX_EXPERIMENTAL.measureVersion)
    assertEquals(4, RcTargetProfiles.WIDGETS_V6.measureVersion)
    assertEquals(4, RcTargetProfiles.WIDGETS_V7.measureVersion)
    assertEquals(4, RcTargetProfiles.WEAR_WIDGETS.measureVersion)
  }

  test("an undeclared document declares version5 for AndroidX") {
    val adapted = measuredDocument(8, RcProfiles.ANDROIDX).adaptTo(RcTargetProfiles.ANDROIDX)

    assertEquals(5, adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.isPlayable)
    assertTrue(adapted.notices.isEmpty())
  }

  test("an undeclared document declares version4 for older players") {
    listOf(RcTargetProfiles.WIDGETS_V7, RcTargetProfiles.WEAR_WIDGETS).forEach { target ->
      val adapted = measuredDocument(7, target.profiles).adaptTo(target)

      assertEquals(4, adapted.document.header.declaredMeasureVersion, target.name)
      assertTrue(adapted.notices.isEmpty(), target.name)
    }
  }

  test("a fixed level6 header has no property to declare it in") {
    val adapted = measuredDocument(7, RcProfiles.WIDGETS).adaptTo(RcTargetProfiles.WIDGETS_V6)

    assertEquals(false, adapted.document.header.modern)
    assertNull(adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.notices.isEmpty())
  }

  test("a declared version is kept") {
    val v4 = measuredDocument(8, RcProfiles.ANDROIDX, measureVersion = 4)
    val adapted = v4.adaptTo(RcTargetProfiles.ANDROIDX)

    assertEquals(4, adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.notices.isEmpty())
  }

  test("a version5 document for a version4 player keeps its version and is reported") {
    val v5 = measuredDocument(8, RcProfiles.WEAR_WIDGETS, measureVersion = 5)
    val adapted = v5.adaptTo(RcTargetProfiles.WEAR_WIDGETS)

    assertEquals(5, adapted.document.header.declaredMeasureVersion)
    // It still plays there, laid out under the player's own measure: a notice, not a violation.
    assertTrue(adapted.isPlayable, adapted.violations.toString())
    val notice = adapted.notices.single()
    assertEquals(RcProfileViolation.Kind.UNSUPPORTED_FEATURE, notice.kind)
    assertNull(notice.operationIndex)
    assertTrue("measure version 5" in notice.message, notice.message)
  }

  test(
    "a version5 document for the level6 launcher is reported though its header loses the property",
  ) {
    val v5 = measuredDocument(7, RcProfiles.WIDGETS, measureVersion = 5)
    val adapted = v5.adaptTo(RcTargetProfiles.WIDGETS_V6)

    assertEquals(false, adapted.document.header.modern)
    assertEquals(1, adapted.notices.size)
  }
}

private fun measuredDocument(
  level: Int,
  profiles: Int,
  measureVersion: Int? = null,
) =
  RcDocument(
    RcHeader(
      RcVersion(1, level - 6, 0),
      properties =
        listOfNotNull(
          RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(200)),
          RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(100)),
          RcHeaderProperty(DOC_PROFILES, RcHeaderValue.IntValue(profiles)),
          measureVersion?.let {
            RcHeaderProperty(RcHeader.FEATURE_MEASURE_VERSION, RcHeaderValue.IntValue(it))
          },
        ),
    ),
    emptyList(),
  )
