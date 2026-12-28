package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import ee.schimke.composeai.rcplayer.editstream.RcIdRemap
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcDocumentRewriter

/**
 * [document] as [extensions] rewrite it ([RcPlayerExtension.createRewriter]), as the version after
 * the one last returned; null when none does, and it is played as it is. [source] is the version
 * [document] is of, whose renumbering says how it continues the one before.
 */
@Composable
internal fun rememberRcRewritten(
  document: () -> RcDocument,
  source: RcPreparedDocument,
  extensions: RcPlayerExtensions,
): RcDocumentVersion? {
  if (extensions.extensions.isEmpty()) return null
  val rewritten = remember(extensions) { RcRewrittenVersions(extensions) }
  val version = rewritten.show(document(), source)
  SideEffect { rewritten.played() }
  return version
}

private class RcRewrittenVersions(private val extensions: RcPlayerExtensions) {
  private val steps =
    extensions.extensions.mapNotNull { extension ->
      extension.createRewriter(extensions.wire)?.let { Step(extension.wire.id, it) }
    }
  private var source: RcPreparedDocument? = null
  /** What the extensions made last. */
  private var made: RcDocument? = null
  private var version: RcDocumentVersion? = null

  /** A document, and how the one before it continues in it; null when it starts afresh. */
  private class Moved(
    val document: RcDocument,
    val map: ((Int) -> Int)?,
    val ids: Map<Int, Int>?,
    /** Whether it continues the one before with every id where it was. */
    val stays: Boolean = ids?.all { (from, to) -> from == to } == true,
  )

  /** One extension's rewriter, and what it was last asked about. */
  private class Step(private val id: String, private val rewriter: RcDocumentRewriter) {
    private var asked: RcDocument? = null
    /** What it was last given, asked about it or not, and which of those it was last told of. */
    private var given: RcDocument? = null
    private var played: RcDocument? = null

    /** Whether it made another document of what it was last given. */
    var rewrote = false
      private set

    /** What the rewriter makes of [input], or [input] as it is. */
    fun apply(input: Moved): Moved {
      val rewritten = rewrite(input)
      val output = rewritten ?: input
      // What was rewritten and now isn't, or the other way round, continues nothing.
      val continues = rewrote == (rewritten != null)
      rewrote = rewritten != null
      return if (continues) output else Moved(output.document, null, null)
    }

    /** Tells the rewriter that what it was last given is played. */
    fun played() {
      val document = given ?: return
      if (document === played) return
      played = document
      rewriter.played(document)
    }

    private fun rewrite(input: Moved): Moved? {
      val given = input.document
      this.given = given
      if (given.operations.none { it is RcExtensionOperation && it.extensionId == id }) {
        asked = null
        return null
      }
      // What another extension made is a new document each time, though it may say the same. One
      // whose ids moved is another, whatever it says.
      val before = asked?.takeIf { input.map != null }
      val document =
        when {
          before == null -> given
          !input.stays ->
            if (given === before) RcDocument(given.header, given.operations) else given
          before.saysSameAs(given) -> before
          else -> given
        }
      asked = document
      this.given = document
      val made = rewriter.rewrite(document, input.map.takeIf { before != null }) ?: return null
      return Moved(made.document, made.moved?.let { ids -> { id -> ids[id] ?: id } }, made.moved)
    }
  }

  /** What [show] last returned is played. */
  fun played(): Unit = steps.forEach { it.played() }

  fun show(document: RcDocument, source: RcPreparedDocument): RcDocumentVersion? {
    if (steps.isEmpty()) return null
    val sameSource = this.source === source
    val given = Moved(document, remapTo(source), null, stays = sameSource)
    this.source = source
    val next = steps.fold(given) { input, step -> step.apply(input) }
    if (steps.none { it.rewrote }) {
      version = null
      return null
    }
    val shown = version
    // The same document is the same version, unless it starts again or its ids change places.
    if (shown == null || !sameSource || !next.stays || made?.saysSameAs(next.document) != true) {
      // The document may use an extension that is not installed here.
      val wire = RcWireExtensions.of(next.document.operations, extensions.wire)
      val index = RcWireIndex.of(RcDocumentCodec.encode(next.document, wire), wire)
      version = shown?.next(index, next.ids?.let(::remapOf)) ?: RcDocumentVersion(index)
    }
    made = next.document
    return version
  }

  private fun remapOf(moved: Map<Int, Int>): RcIdRemap {
    // An id that isn't listed moves with the one below it, so the one after each that moved is.
    val from =
      (moved.keys + moved.keys.map { it + 1 }).filter { it in DocumentIds }.sorted().toIntArray()
    return RcIdRemap.of(from, IntArray(from.size) { moved[from[it]] ?: from[it] })
  }

  /** How ids moved from the version last shown to [next]; null when it is not a later one of it. */
  private fun remapTo(next: RcPreparedDocument): ((Int) -> Int)? {
    val last = source ?: return null
    return if (last === next) { id -> id } else next.stateRemapFrom(last.stateBase.stateIdentity)
  }
}

private val DocumentIds = RcIdRemap.FIRST_ID until RcIdRemap.FIRST_OPERATOR

private fun RcDocument.saysSameAs(other: RcDocument): Boolean =
  this === other || header == other.header && operations == other.operations
