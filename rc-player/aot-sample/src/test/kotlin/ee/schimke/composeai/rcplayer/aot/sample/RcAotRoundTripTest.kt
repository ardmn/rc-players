package ee.schimke.composeai.rcplayer.aot.sample

import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

/** Every compiled document is the document its `.rc` file decodes to, operation for operation. */
class RcAotRoundTripTest {
  private val corpus = File(System.getProperty("rc.aot.corpus"))
  private val names = System.getProperty("rc.aot.documents").split(',')

  @Test
  fun everyVariantCompiledEveryDocument() {
    for (variant in RcAotVariants.compiled) {
      assertEquals(names.toSet(), variant.prepared.keys, variant.name)
    }
  }

  @Test
  fun compiledDocumentsAreTheDecodedDocuments() {
    for (name in names) {
      val decoded = RcDocumentCodec.decode(File(corpus, name).readBytes())
      val optimized = decoded.optimize()
      for (variant in RcAotVariants.compiled) {
        val expected = if (variant.optimized) optimized else decoded
        val actual = variant.prepared.getValue(name)().document
        assertEquals(expected.header, actual.header, "${variant.name}/$name header")
        assertEquals(expected.operations.size, actual.operations.size, "${variant.name}/$name size")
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
