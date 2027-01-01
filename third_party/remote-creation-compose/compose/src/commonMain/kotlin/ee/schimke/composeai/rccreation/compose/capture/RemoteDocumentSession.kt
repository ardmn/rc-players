package ee.schimke.composeai.rccreation.compose.capture

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Composition
import androidx.compose.runtime.CompositionContext
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.snapshots.Snapshot
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.common.RemoteWriter
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposeApplier
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposeNode
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.layout.RemoteRootNode
import ee.schimke.composeai.rccreation.compose.layout.RenderedPart
import ee.schimke.composeai.rccreation.compose.layout.WrittenParts
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.text.platformUses24HourTime
import kotlin.concurrent.Volatile
import kotlin.concurrent.atomics.AtomicReference
import kotlin.concurrent.atomics.ExperimentalAtomicApi

/**
 * LOCAL PATCH (rc-players): a remote composition that stays alive across edits.
 *
 * [captureCommonRemoteDocument] builds a Recomposer, composes from nothing, renders and throws
 * everything away, on every call. A session instead composes [setContent] once as a child of
 * [parent] — the host's own recomposer or composition — so an edit recomposes only what changed, on
 * the host's frame, and [render] re-records the retained node tree into whatever [RemoteWriter] it
 * is handed. Writing never happens during composition (as upstream enforces), so each render starts
 * from a fresh writer and cleared id caches and gives a complete, self-consistent document.
 */
@OptIn(ExperimentalAtomicApi::class)
public class RemoteDocumentSession(
    private val creationDisplayInfo: RemoteCreationDisplayInfo,
    parent: CompositionContext,
    private val remoteDensity: RemoteDensity = RemoteDensity.from(creationDisplayInfo),
    private val layoutDirection: RemoteLayoutDirection = RemoteLayoutDirection.Ltr,
    /**
     * Who the documents are for: it answers what a component asks (`currentProfileSupports…`).
     * [render] writes into the writer it is handed; make that one with `profile.create` for a
     * writer that keeps to the profile.
     */
    public val profile: Profile = RcPlatformProfiles.ANDROIDX,
    /** What a UI toolkit adds, as for [captureCommonRemoteDocument]. */
    private val platform: RemoteCapturePlatform = RemoteCapturePlatform.None,
) {
    /** The session of rc-creation-compose 3.0.0: [supportedOperations] stood in for a profile. */
    @Deprecated("Pass a Profile.")
    public constructor(
        creationDisplayInfo: RemoteCreationDisplayInfo,
        parent: CompositionContext,
        remoteDensity: RemoteDensity = RemoteDensity.from(creationDisplayInfo),
        layoutDirection: RemoteLayoutDirection = RemoteLayoutDirection.Ltr,
        supportedOperations: Set<Int>,
        platform: RemoteCapturePlatform = RemoteCapturePlatform.None,
    ) : this(
        creationDisplayInfo,
        parent,
        remoteDensity,
        layoutDirection,
        legacyProfile(supportedOperations),
        platform,
    )

    private val rootNode = RemoteRootNode()
    private val applier = RemoteComposeApplier(rootNode)
    private val composition = Composition(applier, parent)
    // Holds the writer between renders. Composition must not write the document, as upstream's
    // capture loop checks; anything written here would carry ids the next render reuses.
    private val compositionWriter = RemoteDocumentWriter(1, 1)
    private val compositionWriterSize = compositionWriter.encodeToByteArray().size
    private val creationState =
        RemoteComposeCaptureState(
            creationDisplayInfo = creationDisplayInfo,
            profile = profile,
            writer = compositionWriter,
            remoteDensity = remoteDensity,
            layoutDirection = layoutDirection,
            platform = EncodeOncePlatform(platform),
        )

    init {
        composition.observeContainers(creationState)
    }

    // KMP (rc-players): the composition writer as the document interface, put back after a render.
    private val compositionDocument = creationState.document

    /**
     * Called after every batch of changes is applied to the retained tree — the point at which a
     * live host re-renders. It runs in the recomposer's apply phase, outside composition.
     */
    public var onChangesApplied: (() -> Unit)?
        get() = applier.onChangesApplied
        set(value) {
            applier.onChangesApplied = value
        }

    /**
     * Called when a state the last [render] read has changed, on whichever thread applied it. A
     * `RemoteCanvas` draw lambda runs at render time, so a state read only there changes no node
     * and applies nothing, yet the document it drew is stale. A live host re-renders on this as it
     * does on [onChangesApplied]. Changes made by a render itself are not reported.
     */
    public var onRenderInputsChanged: (() -> Unit)? = null

    /**
     * Whether a state the last [render] read has changed since. The next [render] clears it, so a
     * host that re-renders for some other reason first has nothing left to render.
     */
    @Volatile
    public var renderInputsChanged: Boolean = false
        private set

    // What the last render read, and while its own apply is notified, what it wrote. Replaced
    // whole, so the apply observer, on any thread, sees one render's sets or the next's.
    @Volatile private var renderInputs = RenderInputs(emptySet(), emptySet(), emptyMap())

    // Nodes a state their last render read has changed for, since: marked changed at the next
    // render. Written from the apply observer, on any thread.
    private val staleNodes = AtomicReference<Set<RemoteComposeNode>>(emptySet())

    private fun markStale(nodes: Collection<RemoteComposeNode>) {
        if (nodes.isEmpty()) return
        while (true) {
            val held = staleNodes.load()
            if (staleNodes.compareAndSet(held, held + nodes)) return
        }
    }

    /**
     * LOCAL PATCH (rc-players): the composition keys of the components the last [render] may have
     * written differently than the render before it, as Compose would recompose them: a component
     * that is new, whose call site recomposed, whose children were inserted, removed or moved, or
     * whose own render read a state that changed. Conservative: a component in it may have rendered
     * the same. One outside it rendered the same, unless what it wrote depends on what the others
     * did (ids shared between components). Keys are those of `LocalKeyedComponentIds`, so this is
     * empty when it is off. The first render reports every component.
     */
    public var changedGroups: Set<Long> = emptySet()
        private set

    /**
     * LOCAL PATCH (rc-players): the component ids the last [render] wrote for components with a
     * composition key (`LocalKeyedComponentIds`), which keep their id from one render to the next.
     */
    public var keyedComponentIds: Set<Int> = emptySet()
        private set

    /**
     * LOCAL PATCH (rc-players): the component ids the last [render] wrote for each component in
     * [changedGroups], and for each component that contains one. Any other keyed component
     * ([keyedComponentIds]) rendered what it rendered the time before, unless what it wrote depends
     * on what the others did.
     */
    public var changedComponentIds: Set<Int> = emptySet()
        private set

    // Every change applied while a render records, held until it knows what it read: such a change
    // may be to a state the render is reading for the first time, which the previous render's reads
    // cannot show. Null outside a render. Only a change to a state the render read makes it stale;
    // the host applying its own, unrelated state meanwhile does not.
    private val changedWhileRendering = AtomicReference<List<Set<Any>>?>(null)

    private val renderInputsObserver = Snapshot.registerApplyObserver { changed, _ ->
        while (true) {
            val held = changedWhileRendering.load() ?: break
            if (changedWhileRendering.compareAndSet(held, held + listOf(changed)))
                return@registerApplyObserver
        }
        val inputs = renderInputs
        val stale = changed.filter { it in inputs.reads && it !in inputs.writes }
        if (stale.isNotEmpty()) {
            markStale(stale.flatMap { inputs.readers[it].orEmpty() })
            markRenderInputsChanged()
        }
    }

    private fun markRenderInputsChanged() {
        renderInputsChanged = true
        onRenderInputsChanged?.invoke()
    }

    /**
     * LOCAL PATCH (rc-players): whether [render] writes a component that did not change by copying
     * the bytes it wrote last time, rather than rendering it again: a version that changed one
     * component of many costs about that component's render, not the whole document's.
     *
     * A component is copied when it is keyed (`LocalKeyedComponentIds`), nothing in it changed
     * ([changedGroups] would not name it or anything in it), it is written into a
     * [RemoteDocumentWriter] and nothing it relied on of what the render shares from one component
     * to the next changed: the ids, the values declared once and reused, the paint the player was
     * sent last ([RcRenderJournal]). Copied or rendered, the document is byte for byte the one a
     * render of everything writes. A component that asks for another's size, or the size of one it
     * holds, a loop, pattern or function, or a render that writes state, is rendered each time.
     */
    public var reuseUnchangedComponents: Boolean = false
        set(value) {
            field = value
            if (!value) forEachNode(rootNode) { it.part = null }
        }

    /** LOCAL PATCH (rc-players): the [RemoteDocumentWriter.partFormat] parts were recorded in. */
    private var partFormat: Any? = null

    /** LOCAL PATCH (rc-players): what the parts of a [render] read and write. */
    private val journal = RcRenderJournal()

    /** LOCAL PATCH (rc-players): how many components the last [render] copied. */
    public var reusedComponentCount: Int = 0
        private set

    /** Applier change count, so a host can skip [render] when nothing was applied. */
    public val changeCount: Long
        get() = applier.changeCount

    public fun setContent(content: @Composable @RemoteComposable () -> Unit) {
        composition.setContent {
            CompositionLocalProvider(
                LocalRemoteComposeCreationState provides creationState,
                LocalRemoteDensity provides remoteDensity,
                LocalIs24HourFormat provides RemoteBoolean(platformUses24HourTime()),
                LocalRemoteLayoutDirection provides layoutDirection,
                // Last, so a toolkit's own layout direction is the one that counts.
                *platform.locals(creationDisplayInfo, layoutDirection).toTypedArray(),
                content = content,
            )
        }
    }

    /** Records the current node tree into [writer] and returns it. */
    public fun <W : RemoteWriter> render(writer: W): W {
        check(compositionWriter.encodeToByteArray().size == compositionWriterSize) {
            "The document was written to during composition"
        }
        try {
            renderInto(writer)
        } finally {
            changedWhileRendering.store(null)
            creationState.document = compositionDocument
            (writer as? RemoteDocumentWriter)?.journal = null
            creationState.journal = null
            // They lead to the canvas, and so to the document and its parts.
            journal.releaseOwners()
        }
        return writer
    }

    private fun renderInto(writer: RemoteWriter) {
        val state = creationState
        // KMP (rc-players): the document interface over the fork's writer.
        state.document = state.adapt(writer)
        state.clearDocumentCaches()
        state.resetComponentIds()
        // Changes applied from here on are seen by this render or held for it.
        changedWhileRendering.store(emptyList())
        renderInputsChanged = false
        val reads = HashSet<Any>()
        val writes = HashSet<Any>()
        // Which nodes read each state, for marking only those changed when it changes.
        val readers = HashMap<Any, MutableSet<RemoteComposeNode>>()
        for (node in staleNodes.exchange(emptySet())) node.changed = true
        val document = writer as? RemoteDocumentWriter
        val reuse = reuseUnchangedComponents && document != null
        reusedComponentCount = 0
        // A part's bytes are its writer's encoding (API level, profile): another writer's
        // render records them afresh rather than copying bytes it would not have written.
        if (reuse && document.partFormat != partFormat) {
            forEachNode(rootNode) { it.part = null }
            partFormat = document.partFormat
        }
        if (reuse) {
            markSubtreeChanges(rootNode)
            document.journal = journal
            state.journal = journal
        } else {
            forEachNode(rootNode) { it.part = null }
        }
        val remoteCanvas = RemoteCanvas(state)
        remoteCanvas.renderingNode = rootNode
        // What each read was, and by which node, in order, for the part around it.
        val readLog = ArrayList<Any?>()
        val snapshot =
            Snapshot.takeMutableSnapshot(
                readObserver = { value ->
                    reads += value
                    val node = remoteCanvas.renderingNode
                    node?.let { readers.getOrPut(value) { HashSet() } += it }
                    if (reuse) {
                        readLog += value
                        readLog += node
                    }
                },
                writeObserver = {
                    writes += it
                    if (journal.recording) journal.uncacheable("a render wrote state")
                },
            )
        if (reuse) {
            fun atBoundary() =
                document.atPartBoundary && state.atPartBoundary && remoteCanvas.flushed
            val writtenParts = WrittenParts(document)
            remoteCanvas.parts = RenderedPart.Renderer { node, render ->
                val part = node.part
                if (node.compositeKey == 0L) {
                    render()
                } else if (
                    part != null &&
                        !node.subtreeChanged &&
                        atBoundary() &&
                        journal.replay(part.recorded)
                ) {
                    writtenParts.copy(part)
                    val read = part.reads
                    for (i in read.indices step 2) {
                        val value = read[i]!!
                        reads += value
                        (read[i + 1] as RemoteComposeNode?)?.let {
                            readers.getOrPut(value) { HashSet() } += it
                        }
                        readLog += value
                        readLog += read[i + 1]
                    }
                    reusedComponentCount++
                } else if (!atBoundary()) {
                    node.part = null
                    render()
                } else {
                    node.part = null
                    val start = document.partMark
                    val partsBefore = writtenParts.count
                    val logStart = readLog.size
                    journal.open()
                    var recorded: RcRenderJournal.Recorded? = null
                    try {
                        render()
                    } finally {
                        recorded = journal.close()
                    }
                    if (recorded != null && atBoundary()) {
                        node.part =
                            writtenParts.keep(
                                recorded,
                                start,
                                partsBefore,
                                readLog.subList(logStart, readLog.size).toTypedArray(),
                            )
                    }
                }
            }
        }
        try {
            snapshot.enter {
                rootNode.render(state, remoteCanvas)
                remoteCanvas.flush()
            }
            changedGroups = takeChangedGroups()
            // The render's own writes are notified by its apply, below, and are no reason to
            // render again; a later change to one of them is.
            renderInputs = RenderInputs(reads, writes, readers)
            val heldChanges = changedWhileRendering.exchange(null).orEmpty()
            val stale = heldChanges.flatMap { changed ->
                changed.filter { it in reads && it !in writes }
            }
            if (stale.isNotEmpty()) {
                markStale(stale.flatMap { readers[it].orEmpty() })
                markRenderInputsChanged()
            }
            // Only a render that wrote state applies. An apply also claims pending global writes,
            // and notifies them on this thread ahead of the recomposer that has to see them first.
            if (snapshot.hasPendingChanges()) snapshot.apply().check()
            renderInputs = RenderInputs(reads, emptySet(), readers)
        } finally {
            snapshot.dispose()
        }
    }

    /** Marks each node whose subtree holds a changed node, itself included. */
    private fun markSubtreeChanges(node: RemoteComposeNode): Boolean {
        var changed = node.changed
        for (child in node.children) if (markSubtreeChanges(child)) changed = true
        node.subtreeChanged = changed
        return changed
    }

    private fun forEachNode(node: RemoteComposeNode, action: (RemoteComposeNode) -> Unit) {
        action(node)
        for (child in node.children) forEachNode(child, action)
    }

    public fun dispose() {
        renderInputsObserver.dispose()
        onRenderInputsChanged = null
        composition.dispose()
    }

    /**
     * Every changed node's key, and the component ids of the keyed nodes and of the changed ones
     * and those containing them, clearing each node's flag for the next render.
     */
    private fun takeChangedGroups(): Set<Long> {
        val keys = HashSet<Long>()
        val keyed = HashSet<Int>()
        val changedIds = HashSet<Int>()
        fun visit(node: RemoteComposeNode): Boolean {
            var changed = node.changed
            node.changed = false
            if (changed && node !== rootNode && node.compositeKey != 0L) keys += node.compositeKey
            for (child in node.children) if (visit(child)) changed = true
            if (node !== rootNode) {
                val id = node.componentIdForToken
                if (node.compositeKey != 0L) keyed += id
                if (changed) changedIds += id
            }
            return changed
        }
        visit(rootNode)
        keyedComponentIds = keyed
        changedComponentIds = changedIds
        return keys
    }

    private class RenderInputs(
        val reads: Set<Any>,
        val writes: Set<Any>,
        val readers: Map<Any, Set<RemoteComposeNode>>,
    )
}

/**
 * [platform], asked once for each image: a live session re-renders on every edit, and a PNG encode
 * costs far more than the rest of a render.
 */
private class EncodeOncePlatform(private val platform: RemoteCapturePlatform) :
    RemoteCapturePlatform by platform {
    private val encoded = HashMap<Any, RemotePngImage?>()

    override fun encodePng(image: Any): RemotePngImage? {
        if (image !in encoded) {
            // Copied: the encoder may write its next image into the same array.
            encoded[image] =
                platform.encodePng(image)?.let {
                    RemotePngImage(it.bytes.copyOf(), it.width, it.height)
                }
        }
        return encoded[image]
    }
}
