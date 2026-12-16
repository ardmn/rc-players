package ee.schimke.composeai.rcplayer.protocol

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RcHeaderMeasureVersionTest {
  @Test
  fun aDocumentThatDeclaresNoMeasureVersionIsCompositional() {
    val header = RcHeader(RcVersion(1, 1, 0))

    assertEquals(RcHeader.MEASURE_VERSION_COMPOSITIONAL, header.measureVersion)
    assertTrue(header.compositionalMeasure)
  }

  @Test
  fun aDeclaredMeasureVersionIsKept() {
    (0..RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS).forEach { version ->
      val header = declaring(version)
      assertEquals(version, header.measureVersion)
      assertFalse(header.compositionalMeasure, "measure version $version")
    }

    assertTrue(declaring(RcHeader.MEASURE_VERSION_COMPOSITIONAL).compositionalMeasure)
  }

  private fun declaring(version: Int) =
    RcHeader(
      RcVersion(1, 1, 0),
      listOf(
        RcHeaderProperty(RcHeader.FEATURE_MEASURE_VERSION, RcHeaderValue.IntValue(version)),
      ),
    )
}
