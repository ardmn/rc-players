package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcDocumentRewriter
import ee.schimke.composeai.rcplayer.runtime.RcExtensionHandler
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcLinkedDocument
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/**
 * A player extension: operations the player does not ship, decoded by [wire], and drawn, evaluated
 * and run as actions by a [RcExtensionSession] the extension creates for each document.
 *
 * Extensions are opt-in. A host passes them to the player it calls; with none passed the player
 * refuses an unknown opcode exactly as it always has, which is also what AndroidX's own players do.
 */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public interface RcPlayerExtension {
  public val wire: RcWireExtension

  /** Called once per played document that contains at least one of this extension's operations. */
  public fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession

  /**
   * What makes another document of one that has this extension's operations, for the player to play
   * in its place; null when they are played as they are. It is how an operation becomes others by
   * something of the host's, such as a list the host changes while the document plays.
   *
   * It is made once for the documents played in one place, and rewrites in composition: what it
   * reads of Compose's state is observed, and when that changes it is asked again. What it returns
   * is played as the next version of what it returned before, so whatever keeps its ids keeps its
   * state and its place in the composition. The session is then made anew, over the new version.
   *
   * With several extensions, each rewrites what those installed before it made. [extensions] are
   * the wire halves of them all, for a rewriter that encodes a document's operations: one without a
   * codec of its own ([RcExtensionOperation.codec]) can only be encoded with its extension's.
   */
  public fun createRewriter(extensions: RcWireExtensions): RcDocumentRewriter? = null

  /**
   * Called when a stream's player starts to follow a creator, each time it connects: the extension
   * may [send] its own half there what it likes, now or later, and hears it through what this
   * returns. The payloads are the extension's own; the player only carries them. A creator without
   * the extension ignores them, and a one-way stream drops them.
   *
   * Called, as [send] has to be, on the main thread.
   */
  public fun connect(send: (payload: ByteArray) -> Unit): RcExtensionConnection? = null
}

/** The player's end of what an extension's two halves say to each other over one stream. */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public interface RcExtensionConnection {
  /**
   * Takes what the creator's half sent, on the main thread. It is from outside: do not trust it.
   */
  public fun receive(payload: ByteArray)

  /** The stream is over, or it starts again with another connection. */
  public fun close() {}
}

/** The per-document half of an [RcPlayerExtension]. */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public interface RcExtensionSession {
  /**
   * Called for each of the extension's operations, in document order, every time the stream that
   * holds it is drawn. Values read through [RcExtensionDrawScope.state] are tracked as the player's
   * own reads are, so a document whose 3D camera follows the clock is redrawn with it.
   */
  public fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {}

  /**
   * Works out the values [operation] declares ([RcExtensionOperation.declaredIds]) and hands them
   * to [values], for what follows it in the document to read. Called for each of the extension's
   * operations wherever the player evaluates the stream that holds it: before layout, and again
   * before [draw]. That may be several times a frame, so the values have to follow from what is
   * read alone: of the operation, and through [RcExtensionValues.state], which is tracked as the
   * player's own reads are.
   */
  public fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {}

  /**
   * Runs [operation] as an action: it is in a click's (or another gesture's) actions, and the user
   * made it. What is set through [values] stays, as a value an action of the document's own changes
   * does.
   */
  public fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {}

  /**
   * Called when a complete drawing of one stream has finished, if this session drew in it.
   * [componentId] is the component the stream belongs to, as [RcExtensionDrawScope.componentId]
   * reports it. Everything the session drew for that component since the previous call for it is
   * the whole of what the document currently shows there.
   */
  public fun endPass(componentId: Int) {}

  /**
   * Whether the player tells this session where the components that hold its operations are
   * ([placed], [removed]). It is asked once, as the session starts; following them costs a layout
   * callback for each such component, and nothing when no session asks.
   */
  public val tracksPlacement: Boolean
    get() = false

  /**
   * Called after layout when a component that holds the extension's operations is first placed, and
   * each time it moves, changes size, is clipped otherwise or becomes invisible, whether or not
   * anything is drawn. That includes the frames of a scroll, so do little here. [placement] is the
   * same object until [removed]. Never called for a component that is only measured.
   */
  public fun placed(placement: RcExtensionPlacement) {}

  /**
   * Called when the component of [placement] is no longer there: it is gone, its layout dropped it,
   * or it left the composition. A version that takes this one's place has a session of its own, so
   * this session's components are all removed, and the next one's placed in the same frame.
   */
  public fun removed(placement: RcExtensionPlacement) {}

  /** Called when the document leaves composition. */
  public fun dispose() {}
}

/** Where a component that holds an extension's operations is, for [RcExtensionSession.placed]. */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public interface RcExtensionPlacement {
  /** The component, as [RcExtensionDrawScope.componentId] reports it. */
  public val componentId: Int

  /** The extension's operations in the component, in document order: its modifiers or drawing. */
  public val operations: List<RcExtensionOperation>

  /**
   * The component's box in the window, in pixels, whether or not it can be seen: outside its
   * padding, and before any offset or transform of its own.
   */
  public val bounds: Rect

  /**
   * The part of [bounds] that is in the window and that no component or container clips away; empty
   * when there is none, and when the component or one around it is invisible. What is drawn over it
   * is not known here, nor that the app is in the background.
   */
  public val visible: Rect

  /** The size of the window, in pixels. */
  public val window: Size
}

/** What the player hands an extension while drawing one of its operations. */
@ExperimentalRcPlayerApi
public interface RcExtensionDrawScope {
  /** The canvas, in the coordinate space of the component being drawn. */
  public val drawScope: DrawScope

  /**
   * The area the drawing covers, in the drawing's own units: [drawScope]'s size undone by the
   * document's root scale. A document with a scaling `ROOT_CONTENT_BEHAVIOR` is drawn under that
   * scale, so an extension that fills its viewport must fill this, not the canvas's size.
   */
  public val size: Size
    get() = drawScope.size

  public val state: RcPlayerState

  /** The current paint colour as unpremultiplied ARGB, with the paint's alpha applied. */
  public val paintColor: Int

  /**
   * The layout component whose drawing this is (a canvas, or a component's draw modifier), or -1
   * for a document drawn as one root stream. A document can draw extension operations in several
   * components in one frame; this tells their passes apart.
   */
  public val componentId: Int

  /** A bitmap the document declared (or drew into), or null if it is not loaded. */
  public fun bitmap(id: Int): ImageBitmap?
}

/**
 * The extensions a player decodes and draws with: pass them to [RcComposePlayer] or
 * [RcStreamPlayer]. The documents embedded in the one it plays get them too. A host that decodes a
 * document itself passes [wire] to `RcDocumentCodec.decode`, and the extensions to the player.
 *
 * Keep one instance (`remember` it, or hold it in a `val`): a player given another starts what it
 * plays afresh.
 */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public class RcPlayerExtensions(extensions: List<RcPlayerExtension>) {
  public constructor(vararg extensions: RcPlayerExtension) : this(extensions.toList())

  public val extensions: List<RcPlayerExtension> = extensions.toList()

  /**
   * The wire half of every extension, for
   * [ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec.decode].
   */
  public val wire: RcWireExtensions = RcWireExtensions(this.extensions.map { it.wire })

  private val byId: Map<String, RcPlayerExtension> = this.extensions.associateBy { it.wire.id }

  internal fun extension(id: String): RcPlayerExtension? = byId[id]

  public companion object {
    public val None: RcPlayerExtensions = RcPlayerExtensions(emptyList())
  }
}

/** The extensions of the player this is in, for the documents embedded in the one it plays. */
internal val LocalRcPlayerExtensions: ProvidableCompositionLocal<RcPlayerExtensions> =
  staticCompositionLocalOf {
    RcPlayerExtensions.None
  }

/** The sessions of one played document, created only for extensions it actually uses. */
@OptIn(ExperimentalRcWireExtension::class)
internal class RcExtensionSessions
private constructor(private val sessions: Map<String, RcExtensionSession>) : RcExtensionHandler {
  /** Sessions that drew since the last [endPass]; a pass that drew nothing reports nothing. */
  private val drewThisPass = LinkedHashSet<RcExtensionSession>()

  /** The sessions that follow where their components are, by extension. */
  val tracking: Map<String, RcExtensionSession> = sessions.filterValues { it.tracksPlacement }

  fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
    val session = sessions[operation.extensionId] ?: return
    drewThisPass += session
    session.draw(operation, scope)
  }

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    sessions[operation.extensionId]?.evaluate(operation, values)
  }

  override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
    sessions[operation.extensionId]?.perform(operation, values)
  }

  fun endPass(componentId: Int) {
    if (drewThisPass.isEmpty()) return
    val drew = drewThisPass.toList()
    drewThisPass.clear()
    drew.forEach { it.endPass(componentId) }
  }

  fun dispose() {
    sessions.values.forEach { it.dispose() }
  }

  companion object {
    fun create(
      extensions: RcPlayerExtensions,
      document: RcDocument,
      linked: RcLinkedDocument,
      state: RcPlayerState,
    ): RcExtensionSessions? {
      if (extensions.extensions.isEmpty()) return null
      val used = LinkedHashSet<String>()
      document.operations.forEach { if (it is RcExtensionOperation) used += it.extensionId }
      // Those only a macro's body holds are first seen where it is called.
      fun visit(nodes: List<RcLinkedNode>) {
        for (node in nodes) {
          when (node) {
            is RcLinkedNode.Operation ->
              (node.operation as? RcExtensionOperation)?.let { used += it.extensionId }
            is RcLinkedNode.Container -> visit(node.children)
          }
        }
      }
      visit(linked.operations)
      if (used.isEmpty()) return null
      return RcExtensionSessions(
        used
          .mapNotNull { id ->
            extensions.extension(id)?.let { id to it.createSession(document, state) }
          }
          .toMap(),
      )
    }
  }
}

internal val LocalRcExtensionSessions: ProvidableCompositionLocal<RcExtensionSessions?> =
  staticCompositionLocalOf {
    null
  }
