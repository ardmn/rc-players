package ee.schimke.composeai.rcconformance.engine

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcconformance.corpus.parseGold
import ee.schimke.composeai.rcconformance.runner.ConformanceRunner
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.threed.Rc3D
import ee.schimke.composeai.rcplayer.threed.Rc3DExtension
import ee.schimke.composeai.rcplayer.threed.RcMatrix3DOp
import ee.schimke.composeai.rcplayer.threed.RcVectorExpression
import kotlin.io.encoding.Base64
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

@OptIn(ExperimentalRcWireExtension::class)
val CmpExtensionTest by testSuite {
  test("extension operations are counted once and run during paint") {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 16, legacyHeight = 16, modern = false),
        listOf(
          RcMatrix3DOp(Rc3D.M3_IDENTITY, List(16) { RcFloatWord.literal(0f) }),
          RcVectorExpression(88, 1, 0, listOf(RcFloatWord.literal(17f))),
        ),
      )
    val bytes = RcDocumentCodec.encode(document, Rc3DExtension.wireExtensions)
    val gold =
      parseGold(
        Json.parseToJsonElement(
            """
      {"format_version":2,"name":"extensions","category":"test","profile":"core",
       "parameters":{"width":16,"height":16},"document_base64":"${Base64.encode(bytes)}",
       "timeline":[{"id":"initial","kind":"paint","frames":2,"measure":false}],
       "checks":[
         {"at":"initial","probe":"ops","channel":"counts","expect":{"Matrix3DOp":1,"VectorExpression":1}},
         {"at":"initial","probe":"float","target":88,"expect":17}
       ]}
      """,
          )
          .jsonObject,
      )
    val result = ConformanceRunner(CmpEngine(RcTypefaceLoader.Empty)).run(gold)
    assertEquals("PASS", result.status, result.error ?: result.diffs.toString())
  }
}
