package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.random.Random

/**
 * Each operation's decoder, given bytes that are not that operation: it reads them as something or
 * refuses them with an [RcWireException], which is what a host catches. Any other failure reaches
 * the host as a crash, and an index out of bounds on Wasm cannot be caught at all.
 *
 * One test per operation, on every target. The bytes depend only on the opcode and the attempt, so
 * a failing test can be run again by its name.
 */
val RcDamagedOperationSuite by testSuite {
  val header =
    RcDocumentCodec.encode(
      RcDocument(RcHeader(RcVersion(1, 0, 0), modern = false), emptyList()),
    )

  for (operation in RcDocumentCodec.supportedOperations) {
    test("${operation.name} (${operation.opcode})") {
      repeat(ATTEMPTS) { attempt ->
        val random = Random(operation.opcode * ATTEMPTS + attempt)
        // Mostly small values, as counts and lengths are, so that the decoder gets past them.
        val body =
          ByteArray(random.nextInt(MAX_BODY_BYTES)) {
            if (random.nextInt(4) == 0) random.nextInt(256).toByte()
            else if (random.nextInt(4) == 0) random.nextInt(8).toByte() else 0
          }
        try {
          RcDocumentCodec.decode(header + operation.opcode.toByte() + body)
        } catch (_: RcWireException) {
          // Refused, as a host expects.
        } catch (failure: Throwable) {
          throw AssertionError("attempt $attempt failed with $failure", failure)
        }
      }
    }
  }
}

private const val ATTEMPTS = 300
private const val MAX_BODY_BYTES = 160
