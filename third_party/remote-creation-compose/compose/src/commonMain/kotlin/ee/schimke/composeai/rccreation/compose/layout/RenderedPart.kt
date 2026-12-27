package ee.schimke.composeai.rccreation.compose.layout

import ee.schimke.composeai.rccreation.common.RcRenderJournal
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter

/**
 * KMP (rc-players): what one node's last render wrote, kept to be written again by copying it when
 * neither the node nor anything below it changed, and nothing it read of the render's shared state
 * reads differently: its record ([recorded]), the bytes it wrote to the body and to the global
 * section, and the states its render read, with the node of its subtree that read each one
 * ([reads], in pairs), which a copy reads again for the next render's sake. See
 * `RemoteDocumentSession.reuseUnchangedComponents`.
 *
 * [body] and [global] are what it wrote before the first of the large parts [inside] it. Most parts
 * have none, so those cost no more than their bytes.
 */
internal class RenderedPart(
    val recorded: RcRenderJournal.Recorded,
    private val body: ByteArray,
    private val global: ByteArray,
    private val inside: List<Inside>,
    val reads: Array<Any?>,
) {
    /** A large [part], and what the part around it wrote after it, up to the next one. */
    class Inside(val part: RenderedPart, val bodyAfter: ByteArray, val globalAfter: ByteArray)

    /** The bytes that [writeTo] writes to the body, those of the parts [inside] included. */
    private val bodySize: Int = body.size + inside.sumOf { it.part.bodySize + it.bodyAfter.size }

    private val globalSize: Int =
        global.size + inside.sumOf { it.part.globalSize + it.globalAfter.size }

    /** Whether the part around it refers to it. Only such parts are [inside] another. */
    val isShared: Boolean
        get() = inside.isNotEmpty() || body.size + global.size >= SHARED_PART_BYTES

    fun writeTo(document: RemoteDocumentWriter) {
        document.reservePart(bodySize, globalSize)
        writePieces(document)
    }

    private fun writePieces(document: RemoteDocumentWriter) {
        document.writePart(body, global)
        for (next in inside) {
            next.part.writePieces(document)
            document.writePart(next.bodyAfter, next.globalAfter)
        }
    }

    private companion object {
        /**
         * A part of fewer bytes is copied into the part around it: that costs less than keeping it.
         */
        const val SHARED_PART_BYTES = 1024
    }

    /** Renders a node, or writes its [RenderedPart] in its place. */
    fun interface Renderer {
        fun render(node: RemoteComposeNode, render: () -> Unit)
    }
}

/**
 * The large parts that a render has written into [document] and that no other part holds yet, in
 * order. A part that is kept takes those written since it began, and stands in their place.
 */
internal class WrittenParts(private val document: RemoteDocumentWriter) {
    private class Placed(val part: RenderedPart, val start: Long, val end: Long)

    private val placed = ArrayList<Placed>()

    val count: Int
        get() = placed.size

    /** Writes [part] again. */
    fun copy(part: RenderedPart) {
        val start = document.partMark
        part.writeTo(document)
        place(part, start)
    }

    /** The part written since [start], when [count] was [countBefore]. */
    fun keep(
        recorded: RcRenderJournal.Recorded,
        start: Long,
        countBefore: Int,
        reads: Array<Any?>,
    ): RenderedPart {
        if (count == countBefore) {
            val (body, global) = document.bytesSince(start)
            return RenderedPart(recorded, body, global, emptyList(), reads).also {
                place(it, start)
            }
        }

        val placedInside = placed.subList(countBefore, count)
        fun bytesUpTo(next: Int, mark: Long) =
            placedInside.getOrNull(next)?.let { document.bytesBetween(mark, it.start) }
                ?: document.bytesSince(mark)
        val (body, global) = bytesUpTo(next = 0, mark = start)
        val inside = placedInside.mapIndexed { index, it ->
            val (bodyAfter, globalAfter) = bytesUpTo(next = index + 1, mark = it.end)
            RenderedPart.Inside(it.part, bodyAfter, globalAfter)
        }
        placedInside.clear()
        val part = RenderedPart(recorded, body, global, inside, reads)
        place(part, start)
        return part
    }

    private fun place(part: RenderedPart, start: Long) {
        if (part.isShared) placed += Placed(part, start, document.partMark)
    }
}
