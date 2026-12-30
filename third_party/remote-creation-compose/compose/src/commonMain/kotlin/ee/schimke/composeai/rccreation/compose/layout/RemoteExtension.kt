// KMP (rc-players): writing a vendor's operations (`RcExtensionOperation`), which AndroidX has the
// format for (its OEM operations) and no creation API yet. See docs/design/RC_OEM_EXTENSIONS.md.

package ee.schimke.composeai.rccreation.compose.layout

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.annotation.RememberInComposition
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.common.RemoteActionData
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.capture.ContainerStates
import ee.schimke.composeai.rccreation.compose.capture.EndExtensionWriterOp
import ee.schimke.composeai.rccreation.compose.capture.LocalRemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCaptureState
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.capture.StartExtensionWriterOp
import ee.schimke.composeai.rccreation.compose.capture.writer
import ee.schimke.composeai.rccreation.compose.state.ProvidedRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.ProvidedRemoteColor
import ee.schimke.composeai.rccreation.compose.state.ProvidedRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.ProvidedRemoteInt
import ee.schimke.composeai.rccreation.compose.state.ProvidedRemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.creationState
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge

/**
 * Where a vendor's operation is built: it turns the document's values into what the operation's
 * fields hold. An operation is built each time the document is written, as it is written, so read
 * the values it takes here and nowhere before.
 */
@ExperimentalRcWireExtension
public class RemoteExtensionScope
internal constructor(private val creationState: RemoteComposeCreationState) {
    /** The ids the operation reads, which say where a value it declares can be declared. */
    internal val reads: MutableSet<Int> = LinkedHashSet()

    /** The id of [value], for a field the operation reads by id. */
    public fun id(value: RemoteValue<*>): Int = creationState.getId(value).also { reads += it }

    /** [value] for a float field: the number itself, or the id of what is computed. */
    public fun float(value: RemoteFloat): RcFloatWord =
        RcFloatWord(creationState.getFloatId(value).toRawBits()).also { word ->
            word.referencedId?.let { reads += it }
        }

    /**
     * The id of [value] for a container's operation that declares it: one of [remoteItemFloat],
     * [remoteItemString] and the like. The operation has it in its
     * [RcExtensionOperation.declaredIds].
     */
    public fun declare(value: RemoteValue<*>): Int = creationState.getId(value)
}

private fun RemoteComposeCreationState.declareExtension(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
    fallback: (RemoteExtensionScope.(id: Int) -> RcOperation)? = null,
): Int {
    val id = document.allocateId()
    val scope = RemoteExtensionScope(this)
    val built = scope.operation(id)
    require(id in built.declaredIds) { "$built does not declare the id it was given, $id" }
    val instead = fallback?.let { listOf(scope.it(id)) }.orEmpty()
    writer.extensionOperation(built, scope.reads, instead)
    return id
}

/**
 * A float that a vendor's operation declares under the id it is given, and the player's extension
 * works out (`RcExtensionSession.evaluate`). It is declared once in a document, by what first reads
 * it; `remember` it in composition.
 */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionFloat(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteFloat = ProvidedRemoteFloat { it.declareExtension(operation) }

/** As [remoteExtensionFloat], for an integer. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionInt(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteInt = ProvidedRemoteInt { it.declareExtension(operation) }

/** As [remoteExtensionFloat], for a boolean: an integer the extension sets to 0 or 1. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionBoolean(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteBoolean = ProvidedRemoteBoolean { it.declareExtension(operation) }

/** As [remoteExtensionFloat], for text. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionString(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteString = ProvidedRemoteString { it.declareExtension(operation) }

/**
 * As [remoteExtensionString], with the text a player without the extension shows: [fallback], which
 * such a player works out as it would any other of the document's. Without one it shows nothing.
 */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionString(
    fallback: RemoteString,
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteString = ProvidedRemoteString { creationState ->
    creationState.declareExtension(operation) { id ->
        when (val text = fallback.constantValueOrNull) {
            null -> RcTextMerge(id, id(fallback), id(RemoteString("")))
            else -> RcTextData(id, text)
        }
    }
}

/** As [remoteExtensionFloat], for a colour. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteExtensionColor(
    operation: RemoteExtensionScope.(id: Int) -> RcExtensionOperation,
): RemoteColor = ProvidedRemoteColor { it.declareExtension(operation) }

/**
 * A float a vendor's container declares for its body ([RemoteExtensionContainer]): give it to
 * [RemoteExtensionScope.declare] in the container's operation, and read it in the content only.
 * `remember` it in composition.
 */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteItemFloat(): RemoteFloat = ProvidedRemoteFloat { it.document.allocateId() }

/** As [remoteItemFloat], for an integer. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteItemInt(): RemoteInt = ProvidedRemoteInt { it.document.allocateId() }

/** As [remoteItemFloat], for a boolean. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteItemBoolean(): RemoteBoolean = ProvidedRemoteBoolean { it.document.allocateId() }

/** As [remoteItemFloat], for text. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteItemString(): RemoteString = ProvidedRemoteString { it.document.allocateId() }

/** As [remoteItemFloat], for a colour. */
@ExperimentalRcWireExtension
@RememberInComposition
public fun remoteItemColor(): RemoteColor = ProvidedRemoteColor { it.document.allocateId() }

/**
 * An action that is a vendor's operation: the player's extension runs it
 * (`RcExtensionSession.perform`) where the action is used, on a click say. Pass the same
 * [operation] lambda (`remember` it if it captures anything) for the action to stay equal.
 */
@ExperimentalRcWireExtension
@Stable
public fun remoteExtensionAction(
    operation: RemoteExtensionScope.() -> RcExtensionOperation,
): RemoteAction = ExtensionAction(operation)

private data class ExtensionAction(
    val operation: RemoteExtensionScope.() -> RcExtensionOperation,
) : RemoteAction {
    override fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> {
        val scope = RemoteExtensionScope(creationState)
        val built = scope.(this@ExtensionAction.operation)()
        return listOf(RemoteActionData.Extension(built, scope.reads))
    }
}

/**
 * Draws a vendor's operation: the player's extension draws it (`RcExtensionSession.draw`), with
 * [paint] when there is one.
 */
@ExperimentalRcWireExtension
public fun RemoteDrawScope.drawExtension(
    paint: RemotePaint? = null,
    operation: RemoteExtensionScope.() -> RcExtensionOperation,
) {
    val canvas = remoteCanvas
    canvas.recordRenderingOp(paint) {
        val scope = RemoteExtensionScope(canvas.creationState)
        val built = scope.operation()
        canvas.creationState.writer.extensionOperation(built, scope.reads)
    }
}

/**
 * Draws [content] in a vendor's container: the operation says what becomes of it where it is played
 * ([RcExtensionOperation.expand]).
 */
@ExperimentalRcWireExtension
public fun RemoteDrawScope.extensionContainer(
    operation: RemoteExtensionScope.() -> RcExtensionOperation,
    content: () -> Unit,
) {
    val canvas = remoteCanvas
    val states = ContainerStates()
    val body =
        canvas.buffer.recordInChildSpan {
            states.start()
            content()
            states.end()
        }
    canvas.recordRenderingOp {
        val writer = canvas.creationState.writer
        StartExtensionWriterOp(operation, states).write(writer, canvas.creationState)
        body.record(canvas.document, canvas.creationState)
        EndExtensionWriterOp.write(writer, canvas.creationState)
    }
}

internal class RemoteExtensionContainerNode : RemoteComposeNode() {
    lateinit var operation: RemoteExtensionScope.() -> RcExtensionOperation
    lateinit var states: ContainerStates

    // It is no component: what its content asks for is the size of the component around it.
    override val supportsComponentToken: Boolean
        get() = false

    override fun render(creationState: RemoteComposeCreationState, remoteCanvas: RemoteCanvas) {
        componentToken = null
        remoteCanvas.writeLayout(StartExtensionWriterOp(operation, states))
        renderChildren(creationState, remoteCanvas)
        remoteCanvas.writeLayout(EndExtensionWriterOp)
    }
}

/**
 * Lays out [content] in a vendor's container, a block of operations: the operation says what
 * becomes of it where it is played ([RcExtensionOperation.expand]), nothing, itself, or a copy for
 * each of some things. What a copy reads of its own thing is a value the operation declares:
 * ```
 * val name = remember { remoteItemString() }
 * RemoteExtensionContainer({ EachContact(declare(name)) }) { RemoteText(name) }
 * ```
 *
 * A state the content makes, such as `remember { MutableRemoteBoolean(false) }`, is one for each
 * copy, as it would be in a loop of Compose's. One made outside the content is one that every copy
 * shares, as is anything else the content declares that reads nothing of a copy's own.
 */
@ExperimentalRcWireExtension
@Composable
@RemoteComposable
public fun RemoteExtensionContainer(
    operation: RemoteExtensionScope.() -> RcExtensionOperation,
    content: @Composable @RemoteComposable () -> Unit,
) {
    val states = remember { ContainerStates() }
    val scopes =
        (LocalRemoteComposeCreationState.current as RemoteComposeCaptureState).containerScopes
    RemoteComposeNode(
        factory = ::RemoteExtensionContainerNode,
        update = {
            set(operation) { this.operation = it }
            set(states) { this.states = it }
        },
        content = {
            scopes.start(states)
            content()
            scopes.end()
        },
    )
}
