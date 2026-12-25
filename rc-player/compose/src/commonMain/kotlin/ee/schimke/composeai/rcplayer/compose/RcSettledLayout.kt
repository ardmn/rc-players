package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.invalidateMeasurement
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth

/**
 * How many throwaway passes a first layout may take before the kept one. AndroidX re-measures until
 * `ComponentValue` stops moving; a document whose sizes feed each other deeper than this still
 * converges, one frame per remaining step, through `onGloballyPositioned`.
 */
private const val MAX_SETTLE_PASSES = 3

/** Collects whether a settling pass moved any `ComponentValue`. */
internal class RcGeometryProbe {
  var changed: Boolean = false
    private set

  fun onPublished(changed: Boolean) {
    if (changed) this.changed = true
  }
}

/** What one player remembers between measures about its settling. */
internal class RcFirstLayoutSettle {
  /** Whether the kept tree has had its first layout. */
  var settled: Boolean = false
  /**
   * The player's own modifier node while it is attached. A pass that composed probes asks it for
   * the measure that runs without them, so the subcomposition disposes them rather than keeping a
   * second tree alive until something else happens to relayout the player.
   */
  var host: RcSettledLayoutNode? = null

  /**
   * Whether the settle moved a value. A player handed a new document recomposes the tree it kept
   * before measure, reading sizes the new document hasn't published yet (zero), and that tree's
   * lookahead stays at them: a card whose height follows its own width collapsed for good, where a
   * fresh player's tree first composes after its settle. So a settle that moves anything gets a
   * tree of its own, composed after it. One that moves nothing — a document reading none of its own
   * geometry — keeps the tree it has, and what lives in it (a focused field, its IME session).
   */
  var moved: Boolean = false
}

private sealed interface RcSettleSlot {
  data class Probe(val pass: Int) : RcSettleSlot

  /** The kept tree: one per settle that moved a value, see [RcFirstLayoutSettle.moved]. */
  data class Content(val settle: RcFirstLayoutSettle?) : RcSettleSlot
}

/**
 * Lays [tree] out with its `ComponentValue`s already settled, on the first frame.
 *
 * A document can read its own layout back: `remote-m3`'s edge button caps its label's width with an
 * expression over the button's measured `ComponentValue` width. The player publishes geometry once
 * a component has been measured, but composition resolves every modifier *before* anything is
 * measured, so the first frame laid the label out against a width of 0. The label then had nothing
 * to draw into, and the frame after that animated it open from zero over the default 300 ms bounds
 * spec — a visible reveal AndroidX never shows, because it measures again until `ComponentValue`
 * stops moving before it draws anything.
 *
 * This does the same within one Compose frame. The kept tree is subcomposed, so it composes during
 * measure; before it, up to [MAX_SETTLE_PASSES] throwaway copies are composed and measured with a
 * [RcGeometryProbe], publishing every tracked component's size as it is measured — and refreshing
 * the expressions over it — until a pass moves nothing. The kept tree then composes against the
 * settled values and is never laid out at the unsettled ones, so nothing animates from them.
 *
 * Settling runs once per document, for its first layout. Everything after that — a resize, or
 * geometry the document moves itself with an action or an animation — takes the existing path:
 * publish after placement, recompose next frame. Settling on every constraint change would compose
 * the whole tree up to three extra times per frame for a host that animates the player's size.
 * Position is published only after placement, so a document that reads a component's *position*
 * still takes a frame for it.
 */
@Composable
internal fun RcSettledLayout(
  modifier: Modifier,
  documentSize: IntSize,
  settle: RcFirstLayoutSettle,
  onSettled: () -> Unit,
  tree: @Composable (probe: RcGeometryProbe?) -> Unit,
) {
  SubcomposeLayout(modifier.then(RcSettledLayoutElement(documentSize, settle))) { constraints ->
    var probed = false
    if (!settle.settled) {
      var changed = false
      for (pass in 0 until MAX_SETTLE_PASSES) {
        val probe = RcGeometryProbe()
        subcompose(RcSettleSlot.Probe(pass)) { tree(probe) }.forEach { it.measure(constraints) }
        probed = true
        if (!probe.changed) break
        changed = true
      }
      // Text a document derives from a component's size was computed before the probes moved
      // it; the kept tree composes next, and has to read the settled text.
      if (changed) onSettled()
      settle.moved = changed
      settle.settled = true
    }
    val slot = RcSettleSlot.Content(settle.takeIf { it.moved })
    val placeables = subcompose(slot) { tree(null) }.map { it.measure(constraints) }
    val width =
      constraints.constrainWidth(placeables.maxOfOrNull { it.width } ?: constraints.minWidth)
    val height =
      constraints.constrainHeight(placeables.maxOfOrNull { it.height } ?: constraints.minHeight)
    layout(width, height) {
      placeables.forEach { it.place(0, 0) }
      // Once: this block runs again whenever the player is placed again without being measured.
      if (probed) {
        probed = false
        settle.host?.remeasureWithoutProbes()
      }
    }
  }
}

/**
 * `SubcomposeLayout` cannot answer intrinsic measurements, and throws when asked. The player could
 * before this wrapper existed, so a host measuring it inside `IntrinsicSize` would now crash. This
 * answers with the size the document declares — its header's width and height, which the header
 * defaults rather than leaves at zero — because the tree's real intrinsics would need it composed,
 * and on the first query it has not been. It is deliberately not the last measured size: a parent
 * that sizes the player from its intrinsics would feed that back in, and a first answer of zero
 * would keep the player collapsed for good.
 *
 * It is also how the layout asks for the measure that disposes its probes
 * ([RcSettledLayoutNode.remeasureWithoutProbes]).
 */
private data class RcSettledLayoutElement(
  val documentSize: IntSize,
  val settle: RcFirstLayoutSettle,
) : ModifierNodeElement<RcSettledLayoutNode>() {
  override fun create() = RcSettledLayoutNode(documentSize, settle)

  override fun update(node: RcSettledLayoutNode) {
    node.documentSize = documentSize
    node.follow(settle)
  }
}

internal class RcSettledLayoutNode(
  var documentSize: IntSize,
  private var settle: RcFirstLayoutSettle,
) : Modifier.Node(), LayoutModifierNode {
  override fun onAttach() {
    settle.host = this
  }

  override fun onDetach() {
    if (settle.host === this) settle.host = null
  }

  fun follow(next: RcFirstLayoutSettle) {
    if (next === settle) return
    if (settle.host === this) settle.host = null
    settle = next
    settle.host = this
  }

  /**
   * Measures the player again once the placement calling this is done, still within the same frame:
   * a later frame would leave the probes' nodes in the tree, and so in its semantics, beside the
   * kept one on the player's first frame.
   *
   * It asks for the measure rather than writing snapshot state the measure reads. Compose can lose
   * the reads of a whole measure pass: `SnapshotStateObserver` drops its record of measure reads
   * when a node is removed while that record is empty, and a pass already under way goes on writing
   * to the dropped one. A placeholder giving way to a card inside a `SubcomposeLayout` does exactly
   * that. A state written from placement then never brought the measure back, only the placement,
   * which wrote it again: the player laid itself out on every frame for as long as it was shown.
   */
  fun remeasureWithoutProbes() {
    invalidateMeasurement()
  }

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val placeable = measurable.measure(constraints)
    return layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

  override fun IntrinsicMeasureScope.minIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = documentSize.width

  override fun IntrinsicMeasureScope.maxIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = documentSize.width

  override fun IntrinsicMeasureScope.minIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = documentSize.height

  override fun IntrinsicMeasureScope.maxIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = documentSize.height
}
