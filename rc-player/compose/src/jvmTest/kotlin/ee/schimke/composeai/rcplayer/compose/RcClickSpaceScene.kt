package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset

/** The modifiers the flat layout lays out itself (`rcPlainComponents`). */
private val FLAT_STEPS =
  setOf(Step.PADDING, Step.FRACTIONAL_PADDING, Step.LARGE_PADDING, Step.ROUNDED_CLIP, Step.NONE)

/** One press: every field is a dimension of the space, [slots] places the three modifiers. */
internal data class Scene(
  val component: Component,
  val flatten: Boolean,
  val clicks: Int,
  val modifiers: List<Step>,
  val slots: List<Int>,
  val surroundings: Surroundings,
  val point: Point,
  val pointBox: Int,
  val side: Side,
  val gesture: Gesture,
  val change: Change,
  val pressed: Int,
  val secondBox: Int,
  /** How many clicks the moving offset stands after: none moves the whole component. */
  val clicksBeforeMove: Int,
) {
  /** How many clicks the component has when the first finger lands. */
  val clicksAtDown: Int
    get() = if (change == Change.ONE_CLICK_TO_SEVERAL) 1 else clicks

  /** How many clicks it has once the change is in. */
  val clicksAfterChange: Int
    get() =
      when (change) {
        Change.THREE_CLICKS_TO_TWO -> clicks - 1
        Change.ALL_CLICKS_TO_ONE -> 1
        else -> clicks
      }

  val components: Int
    get() = if (surroundings == Surroundings.SIDE_BY_SIDE) 2 else 1

  /** The chain in written order; `null` stands for a click. */
  val chain: List<Step?>
    get() = buildList {
      for (slot in 0..clicks) {
        modifiers.indices
          .filter { minOf(slots[it], clicks) == slot && modifiers[it] != Step.NONE }
          .forEach { add(modifiers[it]) }
        if (slot < clicks) add(null)
      }
    }

  val isValid: Boolean
    get() =
      chain.count { it == Step.SCROLL } <= 1 &&
        // Paddings must leave the box a width.
        chain.sumOf { it?.inset?.toDouble() ?: 0.0 } < RcClickChainPlayer.BOX_SIDE / 2 &&
        unambiguous() &&
        sameCancelUnderEitherRounding() &&
        (gesture != Gesture.LEAVE_TO_CUT_OFF || cutOffPoint() != null) &&
        !(component.isText && surroundings == Surroundings.WITH_CLICKABLE_CHILD) &&
        !dropsSteps &&
        !(change == Change.THREE_CLICKS_TO_TWO && clicks < MAX_CLICKS) &&
        // A change happens during one press; a second tap would be a press on the changed scene.
        !(gesture == Gesture.DOUBLE_TAP && change != Change.NONE)

  /**
   * The flat layout takes a row or column with direct children for plain whatever its modifiers
   * are, and leaves out those it has no layout for: a defect of its own, with one click too.
   */
  private val dropsSteps: Boolean
    get() =
      flatten &&
        (component == Component.ROW_DIRECT || component == Component.COLUMN_DIRECT) &&
        (change == Change.BOX_MOVES || chain.any { it != null && it !in FLAT_STEPS })

  /** Whether every modifier of the component is one the flat layout has. */
  val staysFlat: Boolean
    get() = flatten && change != Change.BOX_MOVES && chain.all { it == null || it in FLAT_STEPS }

  override fun toString(): String =
    "$component flatten=$flatten chain=${chain.map { it ?: "CLICK" }} $surroundings " +
      "$gesture $change point=$point(box $pointBox, $side) component#$pressed" +
      if (change == Change.BOX_MOVES) " offset after $clicksBeforeMove clicks" else ""

  /**
   * Whether rounding a fractional padding either way leaves each finger, and a 1 px drift, in the
   * same boxes of every component: the spec does not say how 10.4 px rounds.
   */
  private fun unambiguous(): Boolean {
    val down = downPoint()
    val first = if (gesture == Gesture.DRIFT) listOf(down, down + Offset(1f, 0f)) else listOf(down)
    val second =
      if (gesture.secondFinger) listOf(secondPoint() - originOf(pressed)) else emptyList()
    // The second finger may land after the moving offset has run.
    val layouts = if (change == Change.BOX_MOVES) listOf(false, true) else listOf(false)
    return (0 until components).all { component ->
      val shift = originOf(pressed) - originOf(component)
      val own = component == pressed
      first.all { sameBoxes(it + shift, clamped = own, moved = false) } &&
        second.all { point -> layouts.all { sameBoxes(point + shift, clamped = own, it) } }
    }
  }

  /** Whether [point] is in the same boxes under the narrowest and the widest rounding. */
  private fun sameBoxes(point: Offset, clamped: Boolean, moved: Boolean): Boolean {
    fun held(rounded: Int): List<Boolean> {
      val component = componentBox(rounded, moved)
      val at = if (clamped) point.inside(component) else point
      return (listOf(component) + clickBoxes(rounded, moved)).map { it.holds(at) }
    }
    return held(NARROWEST_INSET) == held(WIDEST_INSET)
  }

  private fun sameCancelUnderEitherRounding(): Boolean {
    val path = fingerPath()
    val chosen = chosenClick(path.first(), clicksAtDown)
    fun cancels(rounded: Int): List<Boolean> {
      val box = ownClickBoxes(rounded)[chosen]
      return path.drop(1).map { box.cancelsAt(it, gesture.mouse) }
    }
    return cancels(NARROWEST_INSET) == cancels(WIDEST_INSET)
  }
}
