package ee.schimke.composeai.rcplayer.aot.sample

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import kotlin.test.assertEquals

/** Every compiled document is the document its `.rc` file decodes to, operation for operation. */
val RcAotRoundTripTest by testSuite {
  testSuite("every variant compiled every document") {
    for (variant in RcAotVariants.compiled) {
      test(variant.name) {
        assertEquals(names.toSet(), variant.prepared.keys, variant.name)
      }
    }
  }

  testSuite("compiled documents are the decoded documents") {
    for (name in names) {
      test(name) {
        val decoded = RcDocumentCodec.decode(File(corpus, name).readBytes())
        val optimized = decoded.optimize()
        for (variant in RcAotVariants.compiled) {
          val expected = if (variant.optimized) optimized else decoded
          val actual = variant.prepared.getValue(name)().document
          assertEquals(expected.header, actual.header, "${variant.name}/$name header")
          assertEquals(
            expected.operations.size,
            actual.operations.size,
            "${variant.name}/$name size",
          )
          expected.operations.zip(actual.operations).forEachIndexed { index, (e, a) ->
            assertEquals(e, a, "${variant.name}/$name operation $index")
          }
          assertEquals(
            RcDocumentCodec.encode(expected).toList(),
            RcDocumentCodec.encode(actual).toList(),
            "${variant.name}/$name bytes",
          )
        }
      }
    }
  }
}

private val corpus = File(System.getProperty("rc.aot.corpus"))

private val names = System.getProperty("rc.aot.documents").split(',')
