package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rcplayer.editstream.RcIdRemap
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import ee.schimke.composeai.rcplayer.runtime.RcLinkedDocument
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcPlayerStateSeed

/**
 * A decoded [document] with the work every player of it would otherwise repeat done once: linking,
 * the layout tree, the touch-expression index, and decoding the document's inline images and fonts.
 *
 * Every player that plays the same document can share one. A feed of cards drawn from one template
 * is the case it exists for: each card that scrolls on screen would otherwise decode, link and
 * build its layout tree again, although only its named values differ. Each [RcComposePlayer] still
 * builds its own player state from its own named values, so nothing one card does (a value, an
 * action, an animation, a touch) reaches another.
 *
 * Construction does all the work, so a host can build one off the main thread ahead of the first
 * frame that needs it. The derived structures are immutable, with two exceptions that stay per
 * player: a bitmap the document allocates to draw into (`ENCODING_EMPTY`) is created fresh for each
 * player, and the inline fonts' instance cache is shared on purpose, because Compose keys its text
 * layout cache on font identity. That cache is filled during composition, so share a prepared
 * document between players on one composition thread.
 */
public class RcPreparedDocument
internal constructor(
  public val document: RcDocument,
  /**
   * The document this one is the next version of ([RcLiveDocument]): its decoded images and its
   * fonts are taken over wherever this document still holds the same bytes, rather than decoded
   * again. Null for a document prepared from scratch.
   */
  previous: RcPreparedDocument?,
) {
  public constructor(document: RcDocument) : this(document, null)

  /**
   * How this version renumbered the ids of the version before it, when a stream made it from that
   * one ([RcLiveDocument]). Null for a document that continues nothing. A player takes the state it
   * kept over through [stateRemapFrom], which may span several versions.
   */
  internal var continues: RcIdRemap? = null

  /**
   * The stream this version belongs to: itself, or the lineage of the version it [continues]. What
   * the player keeps for as long as a stream plays (its animation clock) is keyed on it rather than
   * on the document.
   */
  internal var lineage: RcLineage = RcLineage()

  /**
   * The version whose player state this one is played with: itself, or, for a next version that
   * changed only layout and plain values ([RcPlayerStateSeed.continuesInPlace]), the state base of
   * the version before it. A player keeps one [RcPlayerState] across a run of versions with the
   * same base, taking each in place ([RcPlayerState.absorb]), and with it everything it built over
   * that state, so a component the version did not change is not composed again.
   */
  internal var stateBase: RcPreparedDocument = this

  // Tokens identify the exact base a remap expects without retaining a chain of documents.
  internal val stateIdentity: Any = Any()

  /** The renumberings that led here from earlier state bases, oldest first ([continueState]). */
  private var stateSteps: List<StateStep> = emptyList()

  private class StateStep(val from: Any, val remap: RcIdRemap)

  /** Records that [remap] made this version from [previous], for [stateRemapFrom]. */
  internal fun continueState(previous: RcPreparedDocument, remap: RcIdRemap) {
    val base = previous.stateBase
    stateSteps = (base.stateSteps + StateStep(base.stateIdentity, remap)).takeLast(MAX_STATE_STEPS)
  }

  /**
   * How ids moved from the state base [identity] names to this version, or null when this version
   * does not continue it. Several versions can land before a player composes one, so the base it
   * last played may be some steps back; each step's remap is applied in turn.
   */
  internal fun stateRemapFrom(identity: Any): ((Int) -> Int)? {
    val first = stateSteps.indexOfFirst { it.from === identity }
    if (first < 0) return null
    val steps = stateSteps.subList(first, stateSteps.size)
    return { id -> steps.fold(id) { moved, step -> step.remap.map(moved) } }
  }

  // An edit to an earlier definition need not change the effective value. Let the seed replay
  // the declarations in wire order for these ids, including mixed integer and float writers.
  // Named variables also require full preparation because the host may override them.
  internal val nonRedeclarableIds: Set<Int> by lazy {
    val seen = HashSet<Int>()
    buildSet {
      for (operation in document.operations) {
        if (operation is RcNamedVariable) add(operation.id)
        val id = valueId(operation) ?: continue
        if (!seen.add(id)) add(id)
      }
    }
  }

  /**
   * The key each component is composed under, by component id: what a child keeps its composition
   * (its scroll position, what a custom component remembered) by. A document that continues none
   * keys each component by its id. A stream's next version keeps the previous one's key for each
   * component the changeset only renumbered ([inheritKeys]), so an inserted row moves the rows
   * after it instead of handing each the composition of the one before.
   */
  private var stableKeys: Map<Int, Long>? = null

  internal fun stableKey(componentId: Int): Long =
    stableKeys?.get(componentId) ?: componentId.toLong()

  /** Takes [previous]'s keys for the components [remap] moved here; see [stableKey]. */
  internal fun inheritKeys(previous: RcPreparedDocument, remap: RcIdRemap) {
    val ids = layout?.let(::rcComponentIds) ?: return
    val before = previous.layout?.let(::rcComponentIds) ?: return
    val keys = HashMap<Int, Long>(ids.size * 2)
    for (id in before) {
      val next = remap.map(id)
      if (next in ids) keys[next] = previous.stableKey(id)
    }
    val taken = HashSet(keys.values)
    for (id in ids) {
      if (id in keys) continue
      // A component of its own: its id, unless a moved component already holds that key.
      keys[id] = if (id.toLong() in taken) lineage.freshKey() else id.toLong()
    }
    stableKeys = keys
  }

  internal val linked: RcLinkedDocument = RcDocumentLinker.link(document)
  /**
   * The layout tree. A next version ([previous]) takes over each of [previous]'s nodes it holds
   * unchanged, so a player composes again only the components the version changed
   * ([rcReuseLayout]).
   */
  internal val layout: RcLayoutNode.Root? =
    RcLayoutTree.build(linked)?.let { built ->
      previous?.layout?.let { rcReuseLayout(built, it) } ?: built
    }
  internal val touchExpressions: Map<Int?, List<RcTouchExpression>> =
    rcTouchExpressions(linked.operations)
  internal val declaresFloatAnimation: Boolean =
    document.operations.filterIsInstance<RcFloatExpression>().any { it.animation != null }
  internal val fonts: RcDocumentFonts =
    previous?.takeIf { sameFonts(it.document, document) }?.fonts ?: decodeInlineFonts(document)

  /**
   * What each player's [RcPlayerState] starts from, scanned once: a card's state copies it rather
   * than walking the document's operations again (see [RcPlayerStateSeed]).
   */
  public val stateSeed: RcPlayerStateSeed = RcPlayerStateSeed(document)
  /** The URL and file images the document loads through the host, found once. */
  internal val externalBitmaps: List<RcBitmapData> = rcExternalBitmaps(document, linked)
  /** The document's component offscreen buffers by bitmap id, found once. */
  internal val componentOffscreenBuffers: Map<Int, RcBitmapData> =
    rcComponentOffscreenBuffers(document)
  /** Whether a player needs [RcComponentCaptures]: false for almost every document. */
  internal val capturesComponents: Boolean =
    componentOffscreenBuffers.isNotEmpty() ||
      document.operations.any {
        it is RcDrawToBitmap && it.mode and RcDrawToBitmap.MODE_COMPONENT_ID != 0
      }
  /**
   * Whether a player's first layout settles its `ComponentValue`s by composing throwaway passes
   * first ([RcSettledLayout]). False when the document reads none of its own geometry, or reads it
   * only at paint time (a rounded clip's corners), where a size published from the measure pass is
   * enough: see [rcGeometryReachesLayout].
   */
  internal val settlesFirstLayout: Boolean =
    layout != null && rcGeometryReachesLayout(document.operations)

  /**
   * Scroll variables the document reads, at least one per read scroll ([rcReadScrollVariables]):
   * only a scroll with one tells the document, per value, when its range or viewport changes.
   */
  internal val readScrollVariables: Set<Int> =
    if (layout != null) rcReadScrollVariables(document.operations) else emptySet()

  /**
   * Whether the document can change its layout on its own, and so needs the lookahead pass behind
   * its bounds animations from its first frame; otherwise a player defers that pass until a host
   * value changes or someone touches the document. See [rcChangesLayoutOnItsOwn].
   */
  internal val changesLayoutOnItsOwn: Boolean =
    // Only a layout tree's lookahead pass reads it; a canvas document, which a streaming host
    // replaces on every frame, does not pay for the analysis.
    layout != null &&
      (rcChangesLayoutOnItsOwn(document.operations) || touchExpressions.isNotEmpty())

  /**
   * Whether any layout component can animate its bounds or visibility: one with no animation spec
   * (AndroidX's 300 ms default applies) or an enabled one. False only when every component turned
   * animation off (`animationSpec(enabled = false)`, see rc-player-edit's
   * `withoutDefaultAnimations`): such a document never needs the lookahead pass behind those
   * animations.
   */
  internal val animatesLayout: Boolean = layout?.let(::rcAnimatesLayout) ?: false

  /** The document's text inputs, looked for only by a player that edits them. */
  internal val textInputs: RcTextInputs by lazy { RcTextInputs(document) }

  /** Components [RcFlatContainer] may lay out and draw itself: see [rcPlainComponents]. */
  internal val plainComponents: Set<Int> =
    rcPlainComponents(layout, document, touchExpressions.isNotEmpty(), capturesComponents)
  private val emptyBitmaps: List<RcBitmapData> =
    document.operations.filterIsInstance<RcBitmapData>().filter {
      it.encoding == RcBitmapData.ENCODING_EMPTY
    }
  // Only the decoded images are shared; a blank canvas is allocated per player, never here.
  /** How many inline images this document took over from the one before it, for measurement. */
  internal var reusedImageCount: Int = 0
    private set

  private val decodedImages: Map<Int, ImageBitmap> =
    if (previous != null) reuseInlineImages(previous)
    else
      decodeInlineImages(
        if (emptyBitmaps.isEmpty()) document
        else RcDocument(document.header, document.operations.filter { it !in emptyBitmaps }),
      )

  /**
   * [decodedImages], taking over each of [previous]'s decoded images whose bitmap this document
   * still holds, under whatever id it holds it now: an image decodes again only when its bytes
   * changed.
   */
  private fun reuseInlineImages(previous: RcPreparedDocument): Map<Int, ImageBitmap> {
    val inline =
      document.operations.filterIsInstance<RcBitmapData>().filter {
        it.encoding == RcBitmapData.ENCODING_INLINE
      }
    if (inline.isEmpty()) return emptyMap()
    // Only the declaration that produced each of [previous]'s images: of two under one id, the
    // last one decoded wins, so an earlier one's bytes are not what that id's image shows.
    val old =
      previous.document.operations
        .filterIsInstance<RcBitmapData>()
        .filter { it.encoding == RcBitmapData.ENCODING_INLINE }
        .associateBy { it.imageId }
        .values
    val images = HashMap<Int, ImageBitmap>()
    // In declaration order, so that here too the last declaration of an id wins.
    for (bitmap in inline) {
      val same =
        old.firstOrNull { it === bitmap }
          ?: old.firstOrNull { it.copy(imageId = bitmap.imageId) == bitmap }
      val reused = same?.let { previous.decodedImages[it.imageId] }
      if (reused != null) reusedImageCount++
      val image =
        reused ?: decodeInlineImages(RcDocument(document.header, listOf(bitmap)))[bitmap.imageId]
      if (image != null) images[bitmap.imageId] = image
    }
    return images
  }

  /**
   * One player's inline images: the decoded ones shared, and a fresh blank bitmap for each one the
   * document draws into, so two players never draw into the same pixels.
   */
  /** The images every player shares, without the canvases each gets fresh. */
  internal val sharedImageCount: Int
    get() = decodedImages.size

  internal fun inlineImagesForPlayer(): MutableMap<Int, ImageBitmap> =
    decodedImages.toMutableMap().also { images ->
      emptyBitmaps.forEach { images[it.imageId] = ImageBitmap(it.width, it.height) }
    }

  /**
   * Named variables declared by [document], mapped to their wire type (`RcNamedVariable.*_TYPE`).
   */
  internal val namedVariableTypes: Map<String, Int> =
    document.operations
      .filterIsInstance<ee.schimke.composeai.rcplayer.protocol.RcNamedVariable>()
      .associate { it.name to it.type }

  @OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
  private val inlineEmbeddedDocsDefault =
    kotlin.concurrent.atomics.AtomicReference<Map<Int, RcPreparedDocument?>>(emptyMap())

  @OptIn(ExperimentalRcPlayerApi::class)
  private val inlineEmbeddedDocsExtended =
    mutableMapOf<Pair<Int, RcPlayerExtensions>, RcPreparedDocument?>()

  /**
   * Prepares all inline `BinaryData(TYPE_RC_DOC)` blobs in this document ahead of time (up to
   * [maxDepth] levels deep, defaulting to 1), so a host preparing documents off the main thread can
   * warm embedded children before the first frame.
   */
  @OptIn(ExperimentalRcPlayerApi::class)
  public fun prepareEmbeddedDocuments(maxDepth: Int = 1) {
    require(maxDepth >= 0) { "maxDepth must be >= 0, was $maxDepth" }
    if (maxDepth == 0) return
    document.operations.forEach { op ->
      if (
        op is ee.schimke.composeai.rcplayer.protocol.RcBinaryData &&
          op.type == ee.schimke.composeai.rcplayer.protocol.RcBinaryData.TYPE_RC_DOC
      ) {
        val child = inlineEmbeddedDocument(op.id, op.data, RcPlayerExtensions.None)
        if (maxDepth > 1) child?.prepareEmbeddedDocuments(maxDepth - 1)
      }
    }
  }

  /**
   * Prepares an inline `BinaryData(TYPE_RC_DOC)` payload once and caches it on this
   * [RcPreparedDocument] so every card sharing the parent also shares the prepared child.
   */
  @OptIn(ExperimentalRcPlayerApi::class, kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
  internal fun inlineEmbeddedDocument(
    binaryDataId: Int,
    data: ByteArray,
    extensions: RcPlayerExtensions,
  ): RcPreparedDocument? {
    if (extensions === RcPlayerExtensions.None || extensions.extensions.isEmpty()) {
      val current = inlineEmbeddedDocsDefault.load()
      if (binaryDataId in current) return current[binaryDataId]
      val prepared = runCatching { RcPreparedDocument(decodeCmpDocument(data)) }.getOrNull()
      while (true) {
        val snapshot = inlineEmbeddedDocsDefault.load()
        if (binaryDataId in snapshot) return snapshot[binaryDataId]
        val next = snapshot + (binaryDataId to prepared)
        if (inlineEmbeddedDocsDefault.compareAndSet(snapshot, next)) return prepared
      }
    }
    return inlineEmbeddedDocsExtended.getOrPut(binaryDataId to extensions) {
      runCatching { RcPreparedDocument(decodeCmpDocument(data, extensions)) }.getOrNull()
    }
  }

  public companion object {
    /** How many versions a player may skip and still keep its state. */
    private const val MAX_STATE_STEPS = 32

    /**
     * Decodes [bytes] and prepares the result. A document that uses player extensions is decoded
     * with their wire half (`RcDocumentCodec.decode(bytes, extensions.wire)`) and passed to the
     * constructor instead.
     */
    public fun decode(bytes: ByteArray): RcPreparedDocument =
      RcPreparedDocument(decodeCmpDocument(bytes))
  }
}

/** Whether [a] and [b] embed the same fonts under the same ids, so one's instances serve both. */
private fun sameFonts(a: RcDocument, b: RcDocument): Boolean {
  val before = a.operations.filterIsInstance<RcFontData>()
  val after = b.operations.filterIsInstance<RcFontData>()
  return before.size == after.size &&
    before.indices.all { before[it] === after[it] || before[it] == after[it] }
}

/** A stream's own: what its versions share ([RcPreparedDocument.lineage]). */
internal class RcLineage {
  private var nextKey = 1L shl 32

  /** A key no component id is: ids are 32-bit. */
  fun freshKey(): Long = nextKey++
}

/** Every component id under [root], as the player renders them. */
internal fun rcComponentIds(root: RcLayoutNode): Set<Int> {
  val ids = HashSet<Int>()
  val pending = ArrayDeque<RcLayoutNode>().apply { add(root) }
  while (pending.isNotEmpty()) {
    val node = pending.removeLast()
    ids += node.componentId
    pending.addAll(node.layoutChildren())
    when (node) {
      is RcLayoutNode.Canvas -> node.content?.let(pending::add)
      is RcLayoutNode.Custom -> pending.addAll(node.children)
      else -> Unit
    }
  }
  return ids
}

/**
 * Whether any component under [root] can animate its bounds or visibility
 * ([RcPreparedDocument.animatesLayout]): every component the player renders is visited, a canvas's
 * content and a custom layout's children included. A content wrapper (a container's, or a canvas's)
 * carries no spec and takes its container's bounds, so it is not one.
 */
internal fun rcAnimatesLayout(root: RcLayoutNode): Boolean {
  val pending = ArrayDeque<RcLayoutNode>().apply { add(root) }
  while (pending.isNotEmpty()) {
    val node = pending.removeLast()
    val wrapper = node is RcLayoutNode.Content || node is RcLayoutNode.CanvasContent
    if (!wrapper && node.modifiers.animationSpec?.isEnabled != false) return true
    pending.addAll(node.layoutChildren())
    when (node) {
      is RcLayoutNode.Canvas -> node.content?.let(pending::add)
      is RcLayoutNode.Custom -> pending.addAll(node.children)
      else -> Unit
    }
  }
  return false
}
