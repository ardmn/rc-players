package ee.schimke.composeai.rccreation.bridge

import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** Lower ids are the player's own variables, the same in every document; -1 is no id. */
private const val FIRST_DOCUMENT_ID = 42

/** From here up a NaN-boxed word is an expression operator, not an id. */
private const val FIRST_OPERATOR = 0x300000

/** The style property that lists the text ids of a font's axes (AndroidX `CoreText`). */
internal const val FONT_AXES = 20

/**
 * [document] with each id it allocated replaced by its place among them, so that two documents are
 * equal when they differ only in how their ids are numbered.
 */
internal fun withIdsByOrder(document: ByteArray): ByteArray {
  val renumbered = document.copyOf()
  val placeById = mutableMapOf<Int, Int>()
  fun placeOf(id: Int) = FIRST_DOCUMENT_ID + placeById.getOrPut(id) { placeById.size }
  RcDocumentCodec.scan(
    document,
    object : RcWireScanSink {
      private val offsetsAndKinds = mutableListOf<Pair<Int, Int>>()

      override fun idField(offset: Int, kind: Int) {
        offsetsAndKinds += offset to kind
      }

      override fun operation(start: Int, end: Int, operation: RcOperation) {
        if (operation is RcCoreText && operation.properties.any { it.id == FONT_AXES }) {
          encode(operation.withFontAxes(::placeOf)).copyInto(renumbered, start)
        }
        val allocated =
          if (operation.startsWithHostId()) offsetsAndKinds.drop(1) else offsetsAndKinds
        for ((offset, kind) in allocated) {
          val documentId = RcWireIdField.read(document, offset, kind)
          if (documentId !in -1 until FIRST_DOCUMENT_ID && documentId < FIRST_OPERATOR) {
            RcWireIdField.write(renumbered, offset, kind, placeOf(documentId))
          }
        }
        offsetsAndKinds.clear()
      }
    },
  )
  return renumbered
}

/** The player hands this id to the host, so another number is another behaviour. */
private fun RcOperation.startsWithHostId(): Boolean =
  this is RcHostAction || this is RcHostMetadataAction || this is RcClickArea

/** The wire scan does not report a font's axes as ids. */
private fun RcCoreText.withFontAxes(placeOf: (Int) -> Int): RcCoreText =
  copy(
    properties =
      properties.map { property ->
        if (property is RcTextStyleProperty.IntArrayValue && property.id == FONT_AXES) {
          property.copy(values = property.values.map(placeOf))
        } else {
          property
        }
      },
  )

private fun encode(operation: RcOperation): ByteArray {
  val writer = RcWireWriter()
  RcDocumentCodec.encodeOperation(writer, operation)
  return writer.toByteArray()
}
