package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [adaptTo] declares the measure version (`FEATURE_MEASURE_VERSION`, header key 17) the target lays
 * a document out with when the document declares none, and never changes one it declares.
 */
class RcMeasureVersionAdaptationTest {
  private fun document(level: Int, profiles: Int, measureVersion: Int? = null) =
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

  @Test
  fun eachTargetHasTheMeasureVersionItsPlayerLaysOutWith() {
    assertEquals(5, RcTargetProfiles.ANDROIDX.measureVersion)
    assertEquals(5, RcTargetProfiles.ANDROIDX_VIEW.measureVersion)
    assertEquals(5, RcTargetProfiles.ANDROIDX_EXPERIMENTAL.measureVersion)
    assertEquals(4, RcTargetProfiles.WIDGETS_V6.measureVersion)
    assertEquals(4, RcTargetProfiles.WIDGETS_V7.measureVersion)
    assertEquals(4, RcTargetProfiles.WEAR_WIDGETS.measureVersion)
  }

  @Test
  fun anUndeclaredDocumentDeclaresVersion5ForAndroidX() {
    val adapted = document(8, RcProfiles.ANDROIDX).adaptTo(RcTargetProfiles.ANDROIDX)

    assertEquals(5, adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.isPlayable)
    assertTrue(adapted.notices.isEmpty())
  }

  @Test
  fun anUndeclaredDocumentDeclaresVersion4ForOlderPlayers() {
    listOf(RcTargetProfiles.WIDGETS_V7, RcTargetProfiles.WEAR_WIDGETS).forEach { target ->
      val adapted = document(7, target.profiles).adaptTo(target)

      assertEquals(4, adapted.document.header.declaredMeasureVersion, target.name)
      assertTrue(adapted.notices.isEmpty(), target.name)
    }
  }

  @Test
  fun aFixedLevel6HeaderHasNoPropertyToDeclareItIn() {
    val adapted = document(7, RcProfiles.WIDGETS).adaptTo(RcTargetProfiles.WIDGETS_V6)

    assertEquals(false, adapted.document.header.modern)
    assertNull(adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.notices.isEmpty())
  }

  @Test
  fun aDeclaredVersionIsKept() {
    val v4 = document(8, RcProfiles.ANDROIDX, measureVersion = 4)
    val adapted = v4.adaptTo(RcTargetProfiles.ANDROIDX)

    assertEquals(4, adapted.document.header.declaredMeasureVersion)
    assertTrue(adapted.notices.isEmpty())
  }

  @Test
  fun aVersion5DocumentForAVersion4PlayerKeepsItsVersionAndIsReported() {
    val v5 = document(8, RcProfiles.WEAR_WIDGETS, measureVersion = 5)
    val adapted = v5.adaptTo(RcTargetProfiles.WEAR_WIDGETS)

    assertEquals(5, adapted.document.header.declaredMeasureVersion)
    // It still plays there, laid out under the player's own measure: a notice, not a violation.
    assertTrue(adapted.isPlayable, adapted.violations.toString())
    val notice = adapted.notices.single()
    assertEquals(RcProfileViolation.Kind.UNSUPPORTED_FEATURE, notice.kind)
    assertNull(notice.operationIndex)
    assertTrue("measure version 5" in notice.message, notice.message)
  }

  @Test
  fun aVersion5DocumentForTheLevel6LauncherIsReportedThoughItsHeaderLosesTheProperty() {
    val v5 = document(7, RcProfiles.WIDGETS, measureVersion = 5)
    val adapted = v5.adaptTo(RcTargetProfiles.WIDGETS_V6)

    assertEquals(false, adapted.document.header.modern)
    assertEquals(1, adapted.notices.size)
  }
}
