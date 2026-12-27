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
 * The bytes of a large part inside it are that part's: [ownBytes] are those before, between and
 * after the [inside] ones.
 */
internal class RenderedPart(
    val recorded: RcRenderJournal.Recorded,
    private val ownBytes: List<Pair<ByteArray, ByteArray>>,
    private val inside: List<RenderedPart>,
    val reads: Array<Any?>,
) {
    /** Whether the part around it refers to it. Only such parts are [inside] another. */
    val isShared: Boolean
        get() =
            inside.isNotEmpty() ||
                ownBytes.single().let { (body, global) ->
                    body.size + global.size >= SHARED_PART_BYTES
                }

    fun writeTo(document: RemoteDocumentWriter) {
        ownBytes.forEachIndexed { i, (body, global) ->
            document.writePart(body, global)
            inside.getOrNull(i)?.writeTo(document)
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
        val inside = placed.subList(countBefore, placed.size)
        val ownBytes = ArrayList<Pair<ByteArray, ByteArray>>(inside.size + 1)
        var ownStart = start
        for (part in inside) {
            ownBytes += document.bytesBetween(ownStart, part.start)
            ownStart = part.end
        }
        ownBytes += document.bytesSince(ownStart)
        val part = RenderedPart(recorded, ownBytes, inside.map { it.part }, reads)
        inside.clear()
        place(part, start)
        return part
    }

    private fun place(part: RenderedPart, start: Long) {
        if (part.isShared) placed += Placed(part, start, document.partMark)
    }
}
