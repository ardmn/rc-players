package ee.schimke.composeai.rccreation.compose.capture

import androidx.compose.runtime.Composition
import androidx.compose.runtime.ExperimentalComposeRuntimeApi
import androidx.compose.runtime.RecomposeScope
import androidx.compose.runtime.tooling.CompositionObserver
import androidx.compose.runtime.tooling.ObservableComposition
import androidx.compose.runtime.tooling.setObserver
import ee.schimke.composeai.rccreation.common.RemoteComposeWriter
import ee.schimke.composeai.rccreation.common.RemoteWriter
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rccreation.compose.state.RemoteStateClock
import ee.schimke.composeai.rccreation.compose.state.RemoteStatePlacement
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation

/** Opens a vendor's container, whose operation is built as it is written. */
internal data class StartExtensionWriterOp(
    val operation: RemoteExtensionScope.() -> RcExtensionOperation,
    val states: ContainerStates,
) : WriterOp {
    override fun write(writer: RemoteComposeWriter, creationState: RemoteComposeCaptureState) {
        val scope = RemoteExtensionScope(creationState)
        writer.startExtension(scope.operation(), scope.reads)
        val placement =
            creationState.statePlacement as ContainerStatePlacement?
                ?: ContainerStatePlacement(writer).also { creationState.statePlacement = it }
        placement.open += states to writer.openExtensions
    }
}

internal data object EndExtensionWriterOp : WriterOp {
    override fun write(writer: RemoteComposeWriter, creationState: RemoteComposeCaptureState) {
        val placement = creationState.statePlacement as ContainerStatePlacement
        placement.open.removeAt(placement.open.lastIndex)
        if (placement.open.isEmpty()) creationState.statePlacement = null
        writer.endExtension()
    }
}

/**
 * When the content of a container was composed, or drawn: a mutable state made meanwhile is the
 * container's own, one for each copy of the content.
 */
internal class ContainerStates {
    /**
     * The runs of the content that made something. Runs with nothing made between them are one, so
     * content that keeps being composed again by itself does not add to them.
     */
    private val runs = ArrayList<LongRange>()
    private var start = 0L

    /** The content, or a part of it, starts to run. */
    fun start() {
        start = RemoteStateClock.next()
        val last = runs.lastOrNull()
        if (last != null && last.last + 1 == start) {
            start = last.first
            runs.removeAt(runs.lastIndex)
        }
    }

    fun end() {
        val end = RemoteStateClock.next()
        if (end > start + 1) runs += start..end
    }

    /** Whether what was made at [madeAt] was made in the content. */
    fun made(madeAt: Long): Boolean = runs.any { madeAt in it }
}

/**
 * Knows which containers' content is being composed. A part of the content can be composed again
 * without the container, and then only its scope says where it is.
 */
@OptIn(ExperimentalComposeRuntimeApi::class)
internal class ContainerScopes : CompositionObserver {
    /** The containers whose content is being composed, outermost first. */
    private val running = ArrayList<ContainerStates>()

    /** The containers each scope in one is in. */
    private val containers = HashMap<RecomposeScope, List<ContainerStates>>()

    /** The scopes composed again by themselves, each with how many containers that put it in. */
    private val resumed = ArrayList<Pair<RecomposeScope, Int>>()

    fun start(states: ContainerStates) {
        running += states
        states.start()
    }

    fun end() {
        running.removeAt(running.lastIndex).end()
    }

    override fun onBeginComposition(composition: ObservableComposition) {
        // Left by a composition that failed.
        running.clear()
        resumed.clear()
    }

    override fun onScopeEnter(scope: RecomposeScope) {
        val known = containers[scope].orEmpty()
        val outer = running.size
        if (known.size > outer && known.subList(0, outer) == running) {
            known.subList(outer, known.size).forEach(::start)
            resumed += scope to known.size - outer
        } else if (known != running) {
            containers[scope] = running.toList()
        }
    }

    override fun onScopeExit(scope: RecomposeScope) {
        if (resumed.lastOrNull()?.first !== scope) return
        repeat(resumed.removeAt(resumed.lastIndex).second) { end() }
    }

    override fun onScopeDisposed(scope: RecomposeScope) {
        containers.remove(scope)
    }

    override fun onReadInScope(scope: RecomposeScope, value: Any) {}

    override fun onEndComposition(composition: ObservableComposition) {}

    override fun onScopeInvalidated(scope: RecomposeScope, value: Any?) {}
}

/** Has [state] know which containers the content of this composition is composed in. */
@OptIn(ExperimentalComposeRuntimeApi::class)
internal fun Composition.observeContainers(state: RemoteComposeCaptureState) {
    setObserver(state.containerScopes)
}

/** The containers whose bodies are being written, outermost first. */
private class ContainerStatePlacement(private val writer: RemoteWriter) : RemoteStatePlacement {
    /** Each one's states, and its number among the writer's open containers. */
    val open = ArrayList<Pair<ContainerStates, Int>>()

    override fun declare(state: Any, madeAt: Long, declare: () -> Int): Int {
        val container = open.lastOrNull { (states, _) -> states.made(madeAt) }
        var id = 0
        writer.declareInExtension(container?.second ?: 0) { id = declare() }
        return id
    }

    override fun outside(content: () -> Unit): Unit = writer.declareInExtension(0, content)
}
