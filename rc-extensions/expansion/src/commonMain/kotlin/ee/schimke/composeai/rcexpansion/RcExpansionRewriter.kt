package ee.schimke.composeai.rcexpansion

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcDocumentRewriter
import ee.schimke.composeai.rcplayer.runtime.RcRewrittenDocument

/**
 * Has a player expand the containers of the extension [extensionId] by what its host holds: return
 * one from `RcPlayerExtension.createRewriter`.
 *
 * [createExpansion] is called for each pass over a document that has such a container, in
 * composition. When Compose state it or its expansion read changes, the player plays another pass
 * as the next version. A copy repeated under the same key keeps its ids then, and so its state and
 * its place in the composition, as does everything outside the container.
 *
 * [extensions] are what `createRewriter` is given. They encode the operations, of any extension,
 * that have no codec of their own ([RcExtensionOperation.codec]).
 */
@ExperimentalRcWireExtension
public class RcExpansionRewriter(
  private val extensionId: String,
  private val extensions: RcWireExtensions,
  private val createExpansion: () -> RcExtensionExpansion,
) : RcDocumentRewriter {
  private var document: RcDocument? = null
  private var expander: RcDocumentExpander? = null

  override fun rewrite(document: RcDocument, moved: ((Int) -> Int)?): RcRewrittenDocument? {
    val before = expander.takeIf { moved != null }
    expander = null
    val containers =
      document.operations.any {
        it is RcExtensionOperation && it.extensionId == extensionId && it.opensContainer
      }
    if (!containers) return null
    val current =
      when {
        before == null || moved == null -> RcDocumentExpander(document, extensions = extensions)
        document === this.document -> before
        else -> before.next(document, moved)
      }
    val expanded = current.expand(mapOf(extensionId to createExpansion()))
    this.document = document
    expander = current
    val ids =
      when (before) {
        null -> null
        current -> emptyMap()
        else -> current.movedIds
      }
    return RcRewrittenDocument(expanded, ids)
  }
}
