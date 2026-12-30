package ee.schimke.composeai.rcvisibility

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcReportVisibilityTest by testSuite {
  val wire = RcWireExtensions(RcPartVisibilityExtension)
  val session = RcReportVisibility("session", valueId = 42, share = 0.5f, afterMillis = 1000)

  for ((name, operation) in
    mapOf(
      "with a value" to session,
      "with none" to session.copy(name = "end", valueId = null, share = 0f, afterMillis = 0),
    )) {
    test("an operation $name is read back as it was written") {
      val header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 10, legacyHeight = 10)
      val bytes = RcDocumentCodec.encode(RcDocument(header, listOf(operation)))
      assertEquals<List<Any>>(
        listOf(operation),
        RcDocumentCodec.decode(bytes, wire).operations,
      )
    }
  }

  for ((name, make) in
    mapOf<String, () -> Unit>(
      "no name" to { session.copy(name = "") },
      "more than all of it" to { session.copy(share = 1.5f) },
      "a share that is no number" to { session.copy(share = Float.NaN) },
      "a negative time" to { session.copy(afterMillis = -1) },
    )) {
    test("$name is refused") { assertFailsWith<IllegalArgumentException> { make() } }
  }
}
