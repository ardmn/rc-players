package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker

/**
 * Whether this is a macro whose body is the operations after it, up to a `ContainerEnd`, and not
 * bytes of its own.
 */
internal val RcOperation.opensMacro: Boolean
  get() = this is RcMacroDefine && body.isEmpty()

/** Whether the operations after this are only defined there, and run where they are used. */
internal val RcOperation.opensDefinition: Boolean
  get() = opensMacro || this is RcReferencedOperations

/** Writes the bodies of a document's macros out as operations, and puts them back. */
internal class RcMacroBodies(private val extensions: RcWireExtensions) {
  /** For each macro in the order they are written: how its body was. */
  private val forms = ArrayList<Form>()

  private enum class Form {
    /** Operations after it, as they are here. */
    Operations,
    /** Bytes of its own. */
    Bytes,
    /** Bytes of its own, and then a `ContainerEnd`, which AndroidX's writer adds. */
    ClosedBytes,
  }

  /** [operations] with the body of every macro after it, one inside another's body as well. */
  fun unfold(operations: List<RcOperation>): List<RcOperation> =
    if (operations.none { it is RcMacroDefine }) operations
    else buildList { unfold(operations, this) }

  private fun unfold(operations: List<RcOperation>, output: MutableList<RcOperation>) {
    val closed = RcDocumentLinker.dropMacroBodyTerminators(operations).size != operations.size
    var index = 0
    while (index < operations.size) {
      val operation = operations[index++]
      if (operation !is RcMacroDefine) {
        output += operation
        continue
      }
      output += RcMacroDefine(operation.id, operation.parameterIds, ByteArray(0))
      if (operation.body.isEmpty()) {
        forms += Form.Operations
        continue
      }
      val end = closed && operations.getOrNull(index)?.opcode == RcOpcodes.CONTAINER_END
      if (end) index++
      forms += if (end) Form.ClosedBytes else Form.Bytes
      unfold(RcDocumentCodec.decodeOperations(operation.body, extensions), output)
      output += RcNoArg(RcOpcodes.CONTAINER_END)
    }
  }

  /** [operations], which were [unfold]ed and have the same macros, with each body as it was. */
  fun fold(operations: List<RcOperation>): List<RcOperation> {
    if (forms.none { it != Form.Operations }) return operations
    val form = forms.iterator()
    var index = 0
    /** What is up to the end of the container that is open, or of the document. */
    fun rest(): List<RcOperation> = buildList {
      var depth = 0
      while (index < operations.size) {
        val operation = operations[index++]
        if (operation.opcode == RcOpcodes.CONTAINER_END && --depth < 0) return@buildList
        if (operation.startsContainer) depth++
        if (operation !is RcMacroDefine) {
          add(operation)
          continue
        }
        when (val was = form.next()) {
          Form.Operations -> {
            add(operation)
            depth++
          }
          else -> {
            val body = rest()
            val codecs = RcWireExtensions.of(body, extensions)
            val output = RcWireWriter()
            body.forEach { RcDocumentCodec.encodeOperation(output, it, codecs) }
            add(
              RcMacroDefine(operation.id, operation.parameterIds, output.toByteArray())
                .with(codecs),
            )
            if (was == Form.ClosedBytes) add(RcNoArg(RcOpcodes.CONTAINER_END))
          }
        }
      }
    }
    return rest()
  }
}
