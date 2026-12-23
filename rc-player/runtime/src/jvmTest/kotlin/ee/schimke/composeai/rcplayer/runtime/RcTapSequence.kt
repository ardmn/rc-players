package ee.schimke.composeai.rcplayer.runtime

/** One step of a generated scenario: a pointer event, a layout change or an accessibility click. */
internal sealed interface Step {
  val timeMillis: Long
}

/** An event of finger [pointer] (0..31); a [RcAndroidxClickOracle.CANCEL] cancels every finger. */
internal class PointerStep(
  val subtype: Int,
  override val timeMillis: Long,
  val x: Float,
  val y: Float,
  val pointer: Int = 0,
) : Step

internal class VisibilityStep(
  override val timeMillis: Long,
  val key: String,
  val visible: Boolean,
) : Step

internal class ReplaceStep(override val timeMillis: Long, val root: RectNode) : Step

internal class SemanticStep(override val timeMillis: Long, val key: String) : Step

/** The layout adds [modifier] to node [nodeKey] as its [index]th click modifier. */
internal class InsertModifierStep(
  override val timeMillis: Long,
  val nodeKey: String,
  val index: Int,
  val modifier: RectModifier,
) : Step

/** The layout removes the click modifier named [modifierName] from node [nodeKey]. */
internal class RemoveModifierStep(
  override val timeMillis: Long,
  val nodeKey: String,
  val modifierName: String,
) : Step

/** A document and the steps played on it; [seed] reproduces it with the generator. */
internal class Sequence(val seed: Int, val root: RectNode, val steps: List<Step>)

/**
 * What one step did: the clicks of the frames painted before it, the clicks it ran itself (an
 * event's, or an accessibility click's), and a down's claim.
 */
internal data class StepOutcome(
  val frames: List<FrameClicks>,
  val clicks: List<OracleClick>,
  val isClaimed: Boolean?,
)

internal data class FrameClicks(val timeMillis: Long, val clicks: List<OracleClick>)

internal fun RectNode.allNodes(): List<RectNode> = listOf(this) + children.flatMap { it.allNodes() }

internal fun RectNode.withVisible(key: String, visible: Boolean): RectNode =
  copy(
    visible = if (this.key == key) visible else this.visible,
    children = children.map { it.withVisible(key, visible) },
  )

internal fun RectNode.withModifiers(
  key: String,
  change: (List<RectModifier>) -> List<RectModifier>,
): RectNode =
  copy(
    modifiers = if (this.key == key) change(modifiers) else modifiers,
    children = children.map { it.withModifiers(key, change) },
  )
