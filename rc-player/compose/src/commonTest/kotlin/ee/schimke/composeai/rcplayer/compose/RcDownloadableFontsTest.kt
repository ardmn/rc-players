package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals

val RcDownloadableFontsTest by testSuite {
  test("finds referenced google families without treating content as a request") {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(
          RcTextData(42, "google:Orbitron"),
          RcTextData(43, "Not a font: google:Unused"),
          RcTextStyle(
            listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)),
          ),
        ),
      )

    assertEquals(
      listOf("Orbitron"),
      rcDownloadableFontRequests(RcDocumentCodec.encode(document)).map { it.family },
    )
  }

  test("a document the decoder cannot read has no requests instead of throwing") {
    // Apple hosts call this before the player; a throw here aborted the app (Kotlin/Native), while
    // the player itself reports an undecodable document through onError.
    val header = RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()))
    val unsupported = header + byteArrayOf(LOAD_BITMAP_UNAVAILABLE.toByte())

    assertEquals(emptyList(), rcDownloadableFontRequests(unsupported))
  }

  test("builds a case insensitive byte backed loader") {
    val loader =
      rcDownloadedTypefaceLoader(
        listOf(RcDownloadedFont("Orbitron", "test-orbitron", byteArrayOf(1, 2, 3))),
      )

    assertEquals(setOf("orbitron"), loader.families)
  }

  test("offline loader advertises fallback families without inventing a typeface") {
    val loader = rcDownloadableFontFallback(listOf("Orbitron"))

    assertEquals(setOf("orbitron"), loader.families)
    assertEquals(null, loader.typeface("orbitron"))
  }
}

/** AndroidX `LOAD_BITMAP`: a constant with no reader anywhere, so no player decodes it. */
private const val LOAD_BITMAP_UNAVAILABLE: Int = 4
