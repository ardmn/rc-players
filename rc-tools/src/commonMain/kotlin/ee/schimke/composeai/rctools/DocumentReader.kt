package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes

/**
 * Documents one after another, as `cat *.rc` or a loop that makes one a minute writes them. Nothing
 * marks where a document ends, so one is known to be whole when the header of the next arrives, or
 * from [settled].
 */
internal class DocumentReader {
  private var held = ByteArray(0)

  /** Takes more bytes; gives the documents that they show to be whole. */
  fun take(bytes: ByteArray): List<ByteArray> {
    held += bytes
    val index = scanned() ?: return emptyList()
    val headers = (0 until index.operationCount).filter { index.opcode(it) == RcOpcodes.HEADER }
    val starts = headers.map(index::start)
    val whole = starts.zipWithNext { from, to -> held.copyOfRange(from, to) }
    starts.lastOrNull()?.let { held = held.copyOfRange(it, held.size) }
    return whole
  }

  /** What is held, if it could be a whole document: every container in it has its end. */
  fun settled(): ByteArray? {
    val index = scanned() ?: return null
    var open = 0
    for (i in 0 until index.operationCount) {
      val opcode = index.opcode(i)
      if (opcode in RcOpcodes.CONTAINER_STARTS) open++
      if (opcode == RcOpcodes.CONTAINER_END) open--
    }
    return held.takeIf { open == 0 }
  }

  /** What is left when there is no more to take. */
  fun rest(): ByteArray = held

  private fun scanned(): RcWireIndex? =
    try {
      if (held.isEmpty()) null else RcWireIndex.of(held)
    } catch (_: RuntimeException) {
      // It stops in the middle of an operation.
      null
    }
}
