package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** Operations that read as well-formed but hold a value AndroidX refuses, one test per value. */
val RcRefusedOperationSuite by testSuite {
  val header = RcHeader(RcVersion(1, 0, 0), modern = false)

  for (step in listOf(0f, -1f)) {
    test("a loop with the literal step $step") {
      val loop =
        RcLoopOperation(
          20,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(step),
          RcFloatWord.literal(3f),
        )
      val bytes =
        RcDocumentCodec.encode(
          RcDocument(header, listOf(loop, RcNoArg(RcOpcodes.CONTAINER_END))),
        )
      val failure = assertFailsWith<RcWireException> { RcDocumentCodec.decode(bytes) }
      assertEquals("step", failure.fieldName)
    }
  }

  // The original comprehensive RPN gold declares 43 words in a single expression.
  for (count in listOf(33, 43)) {
    test("a float expression of $count words") {
      val writer = RcWireWriter()
      writer.writeU8(RcOpcodes.ANIMATED_FLOAT)
      writer.writeInt(42)
      writer.writeInt(count)
      val prefix = RcDocumentCodec.encode(RcDocument(header, emptyList()))
      val failure =
        assertFailsWith<RcWireException> {
          RcDocumentCodec.decode(prefix + writer.toByteArray())
        }
      assertEquals("expression.count", failure.fieldName)
    }
  }
}
