package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * Encodes and indexes documents that are each made from the one before: an operation that is the
 * same instance as one the last document had keeps its bytes, its span and its decoded form,
 * wherever it is now, so a document costs what it changed. An operation is therefore taken not to
 * change once it was in a document given here.
 *
 * [index] answers as [RcWireIndex.of] does for the encoded document. [extensions] are those of
 * operations that have no codec of their own. Not thread-safe.
 */
@ExperimentalRcWireExtension
public class RcDocumentIndexer(
  private val extensions: RcWireExtensions = RcWireExtensions.None,
  private val limits: RcWireLimits = RcWireLimits(),
) {
  private var last: Indexed? = null

  /** A document's operations, its header first, and its index, which has one for each. */
  private class Indexed(val operations: List<RcOperation>, val index: RcWireIndex)

  /** [document] encoded, and indexed. */
  public fun index(document: RcDocument): RcWireIndex {
    // The document may use an extension that is not among those given.
    val wire = RcWireExtensions.of(document.operations, extensions)
    val operations = ArrayList<RcOperation>(document.operations.size + 1)
    operations += document.header
    operations += document.operations
    // A `Skip` covers what follows it, so its operations and the index's don't match up.
    val indexable = operations.none { it is RcSkip }
    val previous = last?.takeIf { indexable && it.index.extensions.readsAs(wire) }
    val index =
      previous?.let { next(it, operations, wire) }
        ?: RcWireIndex.of(RcDocumentCodec.encode(document, wire), wire, limits)
    last =
      if (indexable && index.operationCount == operations.size) Indexed(operations, index) else null
    return index
  }

  /** The index of [operations] with what [previous] has of them, or null when it can't be made. */
  private fun next(
    previous: Indexed,
    operations: List<RcOperation>,
    wire: RcWireExtensions,
  ): RcWireIndex? {
    // The builder makes room for them all before it counts any.
    if (operations.size > limits.maxOperations) {
      throw RcWireException(0, message = "Document exceeds ${limits.maxOperations} operations")
    }
    val runs = runs(previous.operations, operations)
    val whole = runs.singleOrNull()
    if (whole != null && whole.from == 0 && whole.count == previous.operations.size) {
      return previous.index
    }
    val fresh = arrayOfNulls<ByteArray>(runs.size)
    var size = 0L
    var at = 0
    runs.forEachIndexed { i, run ->
      size +=
        if (run.from >= 0) {
          previous.index.end(run.from + run.count - 1) - previous.index.start(run.from)
        } else {
          val output = RcWireWriter()
          for (k in at until at + run.count) {
            RcDocumentCodec.encodeOperation(output, operations[k], wire)
          }
          output.toByteArray().also { fresh[i] = it }.size
        }
      at += run.count
    }
    // The builder checks only what it scans, and here that may be nothing.
    if (size > limits.maxDocumentBytes) {
      throw RcWireException(0, message = "Document exceeds ${limits.maxDocumentBytes} bytes")
    }
    val bytes = ByteArray(size.toInt())
    val builder = RcWireIndex.Builder(bytes, operations.size, limits, wire)
    var offset = 0
    var count = 0
    runs.forEachIndexed { i, run ->
      val written = fresh[i]
      count += run.count
      if (written == null) {
        val start = previous.index.start(run.from)
        val end = previous.index.end(run.from + run.count - 1)
        previous.index.bytes.copyInto(bytes, offset, start, end)
        builder.copyRun(previous.index, run.from, run.count, offset)
        offset += end - start
      } else {
        written.copyInto(bytes, offset)
        builder.scan(offset, offset + written.size)
        offset += written.size
        if (builder.size != count) return null
      }
    }
    return builder.build(hash = null)
  }

  /** [count] operations: those from [from] in the last document, or new ones where it is -1. */
  private class Run(val from: Int, var count: Int)

  private fun runs(before: List<RcOperation>, after: List<RcOperation>): List<Run> {
    val runs = ArrayList<Run>()
    val places by lazy(LazyThreadSafetyMode.NONE) { Places(before) }
    var from = 0
    for (operation in after) {
      val found =
        when {
          before.getOrNull(from) === operation -> from
          // One was replaced, or removed.
          before.getOrNull(from + 1) === operation -> from + 1
          else -> places.of(operation)
        }
      val run = runs.lastOrNull()
      when {
        run == null -> runs += Run(found, 1)
        found < 0 && run.from < 0 -> run.count++
        found >= 0 && run.from >= 0 && found == run.from + run.count -> run.count++
        else -> runs += Run(found, 1)
      }
      if (found >= 0) from = found + 1
    }
    return runs
  }

  /** Where the instances of a document's operations are in it. */
  private class Places(private val operations: List<RcOperation>) {
    private val first = HashMap<RcOperation, Int>(operations.size * 2)
    /** The next operation that equals the one at each place, or -1. */
    private val next = IntArray(operations.size)

    init {
      for (i in operations.indices.reversed()) next[i] = first.put(operations[i], i) ?: -1
    }

    /** A place [operation] is at, or -1; of many equal ones only the first few are tried. */
    fun of(operation: RcOperation): Int {
      var at = first[operation] ?: return -1
      repeat(MAX_TRIED) {
        if (operations[at] === operation) return at
        at = next[at]
        if (at < 0) return -1
      }
      return -1
    }
  }

  private companion object {
    /** Past this, encoding the operation again costs less than looking further for it. */
    const val MAX_TRIED = 16
  }
}

/** Whether these read and write every operation with the same codecs as [other]. */
private fun RcWireExtensions.readsAs(other: RcWireExtensions): Boolean =
  this === other || opcodes == other.opcodes && opcodes.all { codec(it) === other.codec(it) }
