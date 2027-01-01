package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument

/**
 * What an extension has a player play in place of a document that has its operations: another
 * document, which may depend on things of the host's and change with them.
 *
 * A player makes one for the documents it plays in one place, and asks it again whenever the
 * document or anything the last answer read has changed.
 */
public fun interface RcDocumentRewriter {
  /**
   * What to play for [document] now, or null to play it as it is.
   *
   * [moved] says what each id of the document this was last asked about is in this one, which
   * continues it; it is null for the first document, and for one that starts afresh. When nothing
   * but the host's things changed, [document] is the same instance as before; it never is when an
   * id moved.
   */
  public fun rewrite(document: RcDocument, moved: ((Int) -> Int)?): RcRewrittenDocument?

  /**
   * [document] is now what is played, as [rewrite] made it or as it is: called once for each, when
   * its composition has been applied. That includes a later version with none of the extension's
   * operations, which [rewrite] is not asked about. Change what the composition reads here, never
   * in [rewrite].
   */
  public fun played(document: RcDocument) {}
}

/**
 * What an [RcDocumentRewriter] made of a document.
 *
 * [moved] is how the one it made before continues in [document]: what each of that one's ids is
 * now, where that is another id. A player keeps the state of what an id names, so an id must not be
 * given to something else in the version that drops its meaning.
 *
 * An operation must not change once it was in a [document]: a player may take one that is the same
 * instance as in the last document to say the same. It is then not encoded or decoded again, so a
 * rewriter that keeps the operations it did not change has its next document cost less.
 *
 * Null [moved] starts [document] afresh, even if it says the same as the last one. A rewriter is
 * asked again whenever the player is composed again, so it is null only when that is meant.
 */
public class RcRewrittenDocument(
  public val document: RcDocument,
  public val moved: Map<Int, Int>?,
)
