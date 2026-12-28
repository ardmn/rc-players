package ee.schimke.composeai.rccreation.bridge

import ee.schimke.composeai.rcplayer.editstream.RcIdRemap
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

private const val NO_ID = -1

/** The style property that lists the text ids of a font's axes (AndroidX `CoreText`). */
internal const val FONT_AXES = 20

/**
 * [document] with each id it allocated replaced by its place among them, so that two documents are
 * equal when they differ only in how their ids are numbered.
 */
internal fun withIdsByOrder(document: ByteArray): ByteArray {
  val renumbered = document.copyOf()
  val placeById = mutableMapOf<Int, Int>()
  fun placeOf(id: Int) = RcIdRemap.FIRST_ID + placeById.getOrPut(id) { placeById.size }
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
          if (isAllocated(documentId)) {
            RcWireIdField.write(renumbered, offset, kind, placeOf(documentId))
          }
        }
        offsetsAndKinds.clear()
      }
    },
  )
  return renumbered
}

/**
 * Not one of the player's own variables or operators, nor -1, which is no id. A component's id is
 * below that.
 */
private fun isAllocated(documentId: Int): Boolean =
  documentId < NO_ID || documentId in RcIdRemap.FIRST_ID until RcIdRemap.FIRST_OPERATOR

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
