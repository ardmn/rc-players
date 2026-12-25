package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.math.roundToInt
import kotlin.random.Random

/** The click space of the spec (component, chain, surroundings, point, gesture, change). */
abstract class RcClickSpaceModel : RcClickChainTestBase() {

  enum class Component {
    BOX,
    ROW_DIRECT,
    ROW_CONTENT,
    COLUMN_DIRECT,
    COLUMN_CONTENT,
    TEXT,
    CORE_TEXT;

    val isText: Boolean
      get() = this == TEXT || this == CORE_TEXT
  }

  enum class Step {
    NONE,
    PADDING,
    FRACTIONAL_PADDING,
    LARGE_PADDING,
    OFFSET_FORWARD,
    OFFSET_BACK,
    CLIP,
    ROUNDED_CLIP,
    SCROLL,
    TOUCH_DOWN;

    /** How far a padding step narrows the box on each side. */
    val inset: Float
      get() =
        when (this) {
          PADDING -> RcClickChainTestBase.PADDING_INSET
          FRACTIONAL_PADDING -> RcClickSpaceModel.NARROWEST_INSET.toFloat()
          LARGE_PADDING -> RcClickSpaceModel.LARGE_INSET
          else -> 0f
        }
  }

  enum class Surroundings {
    ALONE,
    OVER_CLICKABLE_SIBLING,
    IN_CLICKABLE_PARENT,
    WITH_CLICKABLE_CHILD,
    SIDE_BY_SIDE,
  }

  enum class Point {
    CENTRE,
    LEFT_IN,
    LEFT_OUT,
    TOP_IN,
    TOP_OUT,
    RIGHT_IN,
    RIGHT_OUT,
    BOTTOM_IN,
    BOTTOM_OUT,
    OUT_3,
    OUT_30,
  }

  enum class Gesture(
    val secondFinger: Boolean = false,
    val secondMoves: Boolean = false,
    val firstUpFirst: Boolean = false,
    val mouse: Boolean = false,
  ) {
    TAP,
    MOUSE(mouse = true),
    DOUBLE_TAP,
    HOLD,
    SECOND_UP_FIRST_STILL(secondFinger = true),
    FIRST_UP_FIRST_STILL(secondFinger = true, firstUpFirst = true),
    SECOND_UP_FIRST_MOVING(secondFinger = true, secondMoves = true),
    FIRST_UP_FIRST_MOVING(secondFinger = true, secondMoves = true, firstUpFirst = true),
    LEAVE,
    LEAVE_AND_RETURN,
    LEAVE_ONTO_EDGE,
    MOUSE_LEAVE(mouse = true),
    MOUSE_STAYS(mouse = true),
    LEAVE_TO_CUT_OFF,
    DRIFT,
  }

  enum class Change {
    NONE,
    BOX_MOVES,
    SAME_DOCUMENT,
    ACTIONS_REPLACED,
    FIRST_ACTION_REPLACED,
    LAST_ACTION_REPLACED,
    THREE_CLICKS_TO_TWO,
    ONE_CLICK_TO_TWO,
    ALL_CLICKS_TO_ONE,
    HIDDEN;

    val replacesDocument: Boolean
      get() = this !in listOf(NONE, BOX_MOVES, SAME_DOCUMENT, HIDDEN)

    /** Whether the new document has a new action for the click at [index] of [clicks]. */
    fun replacesAction(index: Int, clicks: Int): Boolean =
      when (this) {
        ACTIONS_REPLACED,
        ONE_CLICK_TO_TWO,
        ALL_CLICKS_TO_ONE -> true
        FIRST_ACTION_REPLACED -> index == 0
        LAST_ACTION_REPLACED -> index == clicks - 1
        else -> false
      }
  }

  enum class Side {
    LEFT,
    TOP,
    RIGHT,
    BOTTOM,
  }

  /** One press: every field is a dimension of the space, [slots] places the three modifiers. */
  data class Scene(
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
      get() = if (change == Change.ONE_CLICK_TO_TWO) 1 else clicks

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
          chain.sumOf { it?.inset?.toDouble() ?: 0.0 } < RcClickChainTestBase.BOX_SIDE / 2 &&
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
      val first =
        if (gesture == Gesture.DRIFT) listOf(down, down + Offset(1f, 0f)) else listOf(down)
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

    /**
     * The box of every click in the component's own coordinates, from the chain's arithmetic; a
     * fractional padding insets [rounded] px, by default the most any rounding does. [moved] is the
     * layout after the moving offset has run its course.
     */
    fun clickBoxes(rounded: Int = NARROWEST_INSET, moved: Boolean = false): List<Rect> =
      handlerBoxes(rounded, moved).filter { it.first == null }.map { it.second }

    /** Every click's own rectangle, whatever clips and viewports cut from it. */
    fun ownClickBoxes(rounded: Int = NARROWEST_INSET, moved: Boolean = false): List<Rect> =
      handlerBoxes(rounded, moved, cut = false).filter { it.first == null }.map { it.second }

    /** The component is the box where its first press handler is written, click or touch-down. */
    fun componentBox(rounded: Int = NARROWEST_INSET, moved: Boolean = false): Rect =
      handlerBoxes(rounded, moved).first().second

    /** Each press handler of the chain, `null` for a click, with the box it is written in. */
    private fun handlerBoxes(
      rounded: Int,
      moved: Boolean,
      cut: Boolean = true,
    ): List<Pair<Step?, Rect>> {
      var rect = Rect(0f, 0f, RcClickChainTestBase.BOX_SIDE, RcClickChainTestBase.BOX_SIDE)
      var clip = Rect(-FAR, -FAR, FAR, FAR)
      var clicksSoFar = 0
      fun moveHere() {
        if (moved && clicksSoFar == clicksBeforeMove) rect = rect.translate(MOVE_DISTANCE, 0f)
      }
      moveHere()
      return buildList {
        for (step in chain) {
          when (step) {
            null -> {
              add(step to if (cut) rect.cutBy(clip) else rect)
              clicksSoFar++
              moveHere()
            }
            Step.TOUCH_DOWN -> add(step to rect.cutBy(clip))
            Step.PADDING ->
              rect = rect.deflate(RcClickChainTestBase.PADDING_INSET.roundToInt().toFloat())
            Step.FRACTIONAL_PADDING -> rect = rect.deflate(rounded.toFloat())
            Step.LARGE_PADDING -> rect = rect.deflate(LARGE_INSET)
            Step.OFFSET_FORWARD -> rect = rect.translate(SHIFT, SHIFT)
            Step.OFFSET_BACK -> rect = rect.translate(-SHIFT, -SHIFT)
            Step.CLIP,
            Step.ROUNDED_CLIP -> clip = rect.cutBy(clip)
            Step.SCROLL -> {
              clip = rect.cutBy(clip)
              // The content is taller than any viewport, so later boxes end at the viewport.
              rect = Rect(rect.left, rect.top, rect.right, FAR)
            }
            Step.NONE -> Unit
          }
        }
      }
    }

    /**
     * The click a finger landing at [down] chooses (S2) among the first [count], as its index; a
     * point outside the component counts as the nearest point inside.
     */
    fun chosenClick(down: Offset, count: Int = clicks, moved: Boolean = false): Int {
      val boxes = clickBoxes(moved = moved).take(count)
      val point = down.inside(componentBox(moved = moved))
      return boxes.indices.lastOrNull { it > 0 && boxes[it].holds(point) } ?: 0
    }

    /**
     * Where a finger leaving the chosen box toward [side] goes: [past] px beyond the edge that
     * cancels. A box with no bottom edge is left to the right instead.
     */
    fun leavingPoint(past: Float = 1f): Offset {
      val down = downPoint()
      val own = ownClickBoxes()[chosenClick(down, clicksAtDown)]
      val edge = if (gesture.mouse) own else own.grownToTouchTarget()
      return when (side) {
        Side.LEFT -> Offset(edge.left - past, down.y)
        Side.TOP -> Offset(down.x, edge.top - past)
        Side.RIGHT -> Offset(edge.right + past, down.y)
        Side.BOTTOM ->
          if (edge.bottom < FAR / 2) Offset(down.x, edge.bottom + past)
          else Offset(edge.right + past, down.y)
      }
    }

    /** The first finger's positions, in the component's coordinates. */
    fun fingerPath(): List<Offset> {
      val down = downPoint()
      return when (gesture) {
        Gesture.LEAVE,
        Gesture.MOUSE_LEAVE -> listOf(down, leavingPoint())
        Gesture.LEAVE_ONTO_EDGE,
        Gesture.MOUSE_STAYS -> listOf(down, leavingPoint(past = 0f))
        Gesture.LEAVE_AND_RETURN -> listOf(down, leavingPoint(), down)
        Gesture.DRIFT -> listOf(down, down + Offset(1f, 0f))
        Gesture.LEAVE_TO_CUT_OFF -> listOfNotNull(down, cutOffPoint())
        else -> listOf(down)
      }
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

    /**
     * A point of the component in a cut-off part of the chosen inner box, past the grown visible
     * box: a press leaving for it cancels only if the cut box is judged. `null` if there is none.
     */
    fun cutOffPoint(): Offset? {
      val down = downPoint()
      val chosen = chosenClick(down, clicksAtDown)
      if (chosen == 0) return null
      val visible = clickBoxes()[chosen].grownToTouchTarget()
      val candidates =
        listOf(
          Offset(visible.right + 1, down.y),
          Offset(visible.left - 1, down.y),
          Offset(down.x, visible.bottom + 1),
          Offset(down.x, visible.top - 1),
        )
      return candidates.firstOrNull { point ->
        listOf(NARROWEST_INSET, WIDEST_INSET).all { rounded ->
          componentBox(rounded).holds(point) &&
            ownClickBoxes(rounded)[chosen].holds(point) &&
            !clickBoxes(rounded)[chosen].grownToTouchTarget().holds(point)
        }
      }
    }

    fun downPoint(): Offset {
      val box = clickBoxes()[pointBox % clicks]
      // Outside points stand past the widest box a rounding allows.
      val widest = clickBoxes(rounded = WIDEST_INSET)[pointBox % clicks]
      val center = box.center
      return when (point) {
        Point.CENTRE -> center
        Point.LEFT_IN -> Offset(box.left + 1, center.y)
        Point.LEFT_OUT -> Offset(widest.left - 1, center.y)
        Point.TOP_IN -> Offset(center.x, box.top + 1)
        Point.TOP_OUT -> Offset(center.x, widest.top - 1)
        Point.RIGHT_IN -> Offset(box.right - 1, center.y)
        Point.RIGHT_OUT -> Offset(widest.right + 1, center.y)
        Point.BOTTOM_IN -> Offset(center.x, box.bottom - 1)
        Point.BOTTOM_OUT -> Offset(center.x, widest.bottom + 1)
        Point.OUT_3 -> outside(NEAR_DISTANCE)
        Point.OUT_30 -> outside(FAR_DISTANCE)
      }
    }

    private fun outside(distance: Float): Offset =
      when (side) {
        Side.LEFT -> Offset(-distance, RcClickChainTestBase.BOX_SIDE / 2)
        Side.TOP -> Offset(RcClickChainTestBase.BOX_SIDE / 2, -distance)
        Side.RIGHT ->
          Offset(RcClickChainTestBase.BOX_SIDE + distance, RcClickChainTestBase.BOX_SIDE / 2)
        Side.BOTTOM ->
          Offset(RcClickChainTestBase.BOX_SIDE / 2, RcClickChainTestBase.BOX_SIDE + distance)
      }

    /** Where component [index] has its top left corner in the scene. */
    fun originOf(index: Int): Offset =
      Offset(ORIGIN + index * RcClickChainTestBase.BOX_SIDE, ORIGIN)

    /** Where the second finger lands, in the scene: the centre of one of [pressed]'s boxes. */
    fun secondPoint(): Offset {
      val boxes = clickBoxes()
      return boxes[secondBox % boxes.size].center + originOf(pressed)
    }
  }

  /** The dimensions, each with the number of values it has. */
  enum class Dimension(val size: Int) {
    COMPONENT(Component.entries.size),
    FLATTEN(2),
    CLICKS(2),
    FIRST_MODIFIER(Step.entries.size),
    SECOND_MODIFIER(Step.entries.size),
    THIRD_MODIFIER(Step.entries.size),
    FIRST_SLOT(MAX_CLICKS + 1),
    SURROUNDINGS(Surroundings.entries.size),
    POINT(Point.entries.size),
    POINT_BOX(MAX_CLICKS),
    GESTURE(Gesture.entries.size),
    CHANGE(Change.entries.size),
  }

  /** A random scene with the dimensions in [fixed] held, or null when no valid one exists. */
  protected fun scene(random: Random, fixed: Map<Dimension, Int> = emptyMap()): Scene? {
    repeat(ATTEMPTS) {
      fun pick(dimension: Dimension) = fixed[dimension] ?: random.nextInt(dimension.size)
      // Half of the unfixed changes and modifiers are none, so most scenes stay plain.
      fun pickOften(dimension: Dimension) =
        fixed[dimension] ?: if (random.nextBoolean()) 0 else random.nextInt(dimension.size)
      val surroundings = Surroundings.entries[pick(Dimension.SURROUNDINGS)]
      val scene =
        Scene(
          component = Component.entries[pick(Dimension.COMPONENT)],
          flatten = pick(Dimension.FLATTEN) == 1,
          clicks = MIN_CLICKS + pick(Dimension.CLICKS),
          modifiers =
            listOf(
              Step.entries[pickOften(Dimension.FIRST_MODIFIER)],
              Step.entries[pickOften(Dimension.SECOND_MODIFIER)],
              Step.entries[pickOften(Dimension.THIRD_MODIFIER)],
            ),
          slots =
            listOf(
              pick(Dimension.FIRST_SLOT),
              random.nextInt(MAX_CLICKS + 1),
              random.nextInt(MAX_CLICKS + 1),
            ),
          surroundings = surroundings,
          point = Point.entries[pick(Dimension.POINT)],
          pointBox = pick(Dimension.POINT_BOX),
          side = Side.entries[random.nextInt(Side.entries.size)],
          gesture = Gesture.entries[pick(Dimension.GESTURE)],
          change = Change.entries[pickOften(Dimension.CHANGE)],
          pressed = if (surroundings == Surroundings.SIDE_BY_SIDE) random.nextInt(2) else 0,
          secondBox = random.nextInt(MAX_CLICKS),
          clicksBeforeMove = 0,
        )
      // Half of the moving offsets stand before all clicks, half between two of them.
      val between = 1 + random.nextInt(scene.clicks - 1)
      val placed = if (random.nextBoolean()) scene.copy(clicksBeforeMove = between) else scene
      if (placed.isValid) return placed
    }
    return null
  }

  /** Every value of every dimension, every pair of values, then seeded random scenes. */
  protected fun space(randomScenes: Int): List<Scene> {
    val random = Random(SEED)
    val cells = Dimension.entries.flatMap { d -> (0 until d.size).map { mapOf(d to it) } }
    val pairs =
      Dimension.entries.flatMap { a ->
        Dimension.entries
          .filter { it > a }
          .flatMap { b ->
            (0 until a.size).flatMap { x -> (0 until b.size).map { y -> mapOf(a to x, b to y) } }
          }
      }
    return (cells + pairs).mapNotNull { scene(random, it) } +
      List(randomScenes) { requireNotNull(scene(random)) } +
      // Few chains cut an inside part of a box, so chance alone rarely leaves for one.
      (0 until CUT_OFF_SCENES).mapNotNull {
        scene(random, mapOf(Dimension.GESTURE to Gesture.LEAVE_TO_CUT_OFF.ordinal))
      } +
      // Nor does it often leave an inner box that is moved off a small component.
      (0 until MOVED_OFF_SCENES).mapNotNull {
        scene(
          random,
          mapOf(
            Dimension.GESTURE to Gesture.LEAVE.ordinal,
            Dimension.FIRST_MODIFIER to Step.LARGE_PADDING.ordinal,
            Dimension.FIRST_SLOT to 0,
            Dimension.SECOND_MODIFIER to Step.OFFSET_FORWARD.ordinal,
          ),
        )
      }
  }

  protected fun componentId(index: Int): Int = COMPONENT_ID + index * HANDLERS

  protected fun handler(component: Int, click: Int): Int = component * HANDLERS + click + 1

  /** The scene's document; [firstOnly] drops every click but the first, [after] is its change. */
  protected fun documentFor(
    scene: Scene,
    firstOnly: Boolean,
    after: Boolean = false,
    ripple: Boolean = false,
  ): RcDocument {
    val components =
      (0 until scene.components).flatMap { component(scene, it, firstOnly, after, ripple) }
    val body =
      when (scene.surroundings) {
        Surroundings.OVER_CLICKABLE_SIBLING ->
          boxHolding(
            STACK_ID,
            content =
              listOf(box(SIBLING_ID)) + blackBox() + click(SIBLING_HANDLER) + END + components,
          )
        Surroundings.IN_CLICKABLE_PARENT ->
          boxHolding(STACK_ID, click(PARENT_HANDLER) + padding(PARENT_INSET), components)
        Surroundings.SIDE_BY_SIDE ->
          listOf(RcRowLayout(STACK_ID, NO_ANIMATION, START, TOP, ZERO)) + components + END
        else -> components
      }
    val columnInset =
      if (scene.surroundings == Surroundings.IN_CLICKABLE_PARENT) ORIGIN - PARENT_INSET else ORIGIN
    return documentOf(
      body = padding(columnInset) + body,
      data =
        listOfNotNull(
          RcTextData(TEXT_ID, "x\n".repeat(TEXT_LINES)),
          RcNamedVariable(MOVE_ID, RcNamedVariable.FLOAT_TYPE, MOVE_NAME).takeIf {
            scene.change == Change.BOX_MOVES
          },
          RcNamedVariable(VISIBILITY_ID, RcNamedVariable.INT_TYPE, VISIBILITY_NAME).takeIf {
            scene.change == Change.HIDDEN
          },
        ),
      sceneSide = SCENE_SIDE,
    )
  }

  private fun component(
    scene: Scene,
    index: Int,
    firstOnly: Boolean,
    after: Boolean,
    ripple: Boolean,
  ): List<RcOperation> {
    val componentId = componentId(index)
    var clickIndex = 0
    // The first click alone always gets a new action, so the reference shows a replaced document.
    fun actionOffset(click: Int): Int {
      val replaced =
        if (firstOnly) scene.change.replacesDocument
        else scene.change.replacesAction(click, scene.clicks)
      return if (after && replaced) REPLACED else 0
    }
    val kept =
      when {
        firstOnly -> 1
        after -> scene.clicksAfterChange
        else -> scene.clicksAtDown
      }
    val move =
      RcOffsetModifier(RcFloatWord(NAN_ID or MOVE_ID), ZERO).takeIf {
        scene.change == Change.BOX_MOVES
      }
    val chain =
      listOfNotNull(move.takeIf { scene.clicksBeforeMove == 0 }) +
        scene.chain.flatMap { step ->
          when (step) {
            null -> {
              val at = clickIndex++
              val written =
                if (at < kept) click(handler(index, at) + actionOffset(at)) else emptyList()
              written + listOfNotNull(move.takeIf { scene.clicksBeforeMove == at + 1 })
            }
            Step.PADDING -> padding()
            Step.FRACTIONAL_PADDING -> padding(FRACTIONAL_INSET)
            Step.LARGE_PADDING -> padding(LARGE_INSET)
            Step.OFFSET_FORWARD -> listOf(offset(SHIFT))
            Step.OFFSET_BACK -> listOf(offset(-SHIFT))
            Step.CLIP -> listOf(RcClipRectModifier)
            Step.ROUNDED_CLIP -> {
              val radius = RcFloatWord.literal(RADIUS)
              listOf(RcRoundedClipRectModifier(radius, radius, radius, radius))
            }
            Step.SCROLL ->
              listOf(RcScrollModifier(RcScrollModifier.VERTICAL, ZERO, ZERO, ZERO), END)
            Step.TOUCH_DOWN -> touchDown(TOUCH_HANDLER)
            Step.NONE -> emptyList()
          }
        }
    val layout =
      when (scene.component) {
        Component.BOX -> box(componentId)
        Component.ROW_DIRECT,
        Component.ROW_CONTENT -> RcRowLayout(componentId, NO_ANIMATION, START, TOP, ZERO)
        Component.COLUMN_DIRECT,
        Component.COLUMN_CONTENT -> RcColumnLayout(componentId, NO_ANIMATION, START, TOP, ZERO)
        Component.TEXT -> text(componentId)
        Component.CORE_TEXT -> coreText(componentId)
      }
    val visibility =
      if (scene.change == Change.HIDDEN) listOf(RcVisibilityModifier(VISIBILITY_ID))
      else emptyList()
    val ripples = if (ripple) listOf<RcOperation>(RcRippleModifier) else emptyList()
    val content =
      when (scene.component) {
        Component.TEXT,
        Component.CORE_TEXT -> emptyList()
        Component.ROW_DIRECT,
        Component.COLUMN_DIRECT -> child(scene, componentId)
        // A box takes child layouts only inside a content component.
        Component.BOX,
        Component.ROW_CONTENT,
        Component.COLUMN_CONTENT ->
          listOf(RcLayoutContent(componentId + CONTENT_OFFSET)) + child(scene, componentId) + END
      }
    return listOf(layout) + visibility + blackBox() + ripples + chain + content + END
  }

  /** A tall transparent child, holding a small clickable one when the surroundings ask for it. */
  private fun child(scene: Scene, parent: Int): List<RcOperation> {
    val inner =
      if (scene.surroundings != Surroundings.WITH_CLICKABLE_CHILD) emptyList()
      else
        listOf(box(parent + INNER_CHILD_OFFSET)) +
          size(CHILD_SIDE, CHILD_SIDE) +
          click(CHILD_HANDLER) +
          END
    val modifiers = size(BOX_SIDE, CONTENT_HEIGHT)
    return if (inner.isEmpty()) listOf(box(parent + CHILD_OFFSET)) + modifiers + END
    else boxHolding(parent + CHILD_OFFSET, modifiers, inner)
  }

  private fun box(id: Int): RcOperation = RcBoxLayout(id, NO_ANIMATION, START, TOP)

  private fun boxHolding(
    id: Int,
    modifiers: List<RcOperation> = emptyList(),
    content: List<RcOperation>,
  ): List<RcOperation> =
    listOf(box(id)) + modifiers + RcLayoutContent(id + CONTENT_OFFSET) + content + END + END

  private fun size(width: Float, height: Float): List<RcOperation> =
    listOf(
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(width)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height)),
    )

  private fun offset(distance: Float): RcOperation =
    RcOffsetModifier(RcFloatWord.literal(distance), RcFloatWord.literal(distance))

  private fun coreText(id: Int): RcOperation =
    RcCoreText(
      textId = TEXT_ID,
      properties =
        listOf(
          RcTextStyleProperty.IntValue(CORE_TEXT_COMPONENT_ID, id),
          RcTextStyleProperty.IntValue(CORE_TEXT_ANIMATION_ID, NO_ANIMATION),
          RcTextStyleProperty.IntValue(CORE_TEXT_COLOR, TEXT_COLOR),
          RcTextStyleProperty.FloatValue(CORE_TEXT_FONT_SIZE, RcFloatWord.literal(FONT_SIZE)),
        ),
    )

  private fun text(id: Int): RcOperation =
    RcTextLayout(
      componentId = id,
      animationId = NO_ANIMATION,
      textId = TEXT_ID,
      color = TEXT_COLOR,
      fontSize = RcFloatWord.literal(FONT_SIZE),
      fontStyle = 0,
      fontWeight = RcFloatWord.literal(FONT_WEIGHT),
      fontFamilyId = -1,
      textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
      overflow = RcTextLayout.OVERFLOW_CLIP,
      maxLines = TEXT_LINES,
    )

  companion object {
    const val SEED = 533

    const val LARGE_INSET = 30f

    /** The modifiers the flat layout lays out itself (`rcPlainComponents`). */
    val FLAT_STEPS =
      setOf(Step.PADDING, Step.FRACTIONAL_PADDING, Step.LARGE_PADDING, Step.ROUNDED_CLIP, Step.NONE)

    /** Compose's minimum touch target side, in px at density 1. */
    const val TOUCH_TARGET = 48f

    /** The box a press is cancelled outside of: grown to the touch target on each short side. */
    fun Rect.grownToTouchTarget(): Rect {
      val x = maxOf(0f, (TOUCH_TARGET - width) / 2)
      val y = maxOf(0f, (TOUCH_TARGET - height) / 2)
      return Rect(left - x, top - y, right + x, bottom + y)
    }

    const val MOVE_STEPS = 3
    const val MOVE_STEP = 40f

    /** How far the moving offset goes, to the right. */
    const val MOVE_DISTANCE = MOVE_STEPS * MOVE_STEP

    /** How far inside its right or bottom edge the nearest point of a box stands. */
    const val EDGE = 0.01f

    /** CoreText property tags (RcFlatClickEdgeTest.text). */
    const val CORE_TEXT_COMPONENT_ID = 1
    const val CORE_TEXT_ANIMATION_ID = 2
    const val CORE_TEXT_COLOR = 3
    const val CORE_TEXT_FONT_SIZE = 5

    /** What a 10.4 px padding insets at most and at least, whichever way it is rounded. */
    const val NARROWEST_INSET = 11
    const val WIDEST_INSET = 10
    const val ATTEMPTS = 3_000
    const val CUT_OFF_SCENES = 150
    const val MOVED_OFF_SCENES = 100
    const val MIN_CLICKS = 2
    const val MAX_CLICKS = 3

    const val SCENE_SIDE = 320f
    const val ORIGIN = 60f
    const val SHIFT = 20f
    const val RADIUS = 16f
    const val FAR = 10_000f
    const val NEAR_DISTANCE = 3f
    const val FAR_DISTANCE = 30f
    const val PARENT_INSET = 20f
    const val CHILD_SIDE = 40f
    const val CONTENT_HEIGHT = 300f
    const val TEXT_LINES = 15
    const val FONT_SIZE = 20f
    const val FONT_WEIGHT = 400f
    const val TEXT_COLOR = 0x00ffffff

    /** Components are [HANDLERS] apart in ids and handlers. */
    const val HANDLERS = 100
    const val REPLACED = 1_000
    const val SIBLING_HANDLER = 50
    const val PARENT_HANDLER = 60
    const val CHILD_HANDLER = 70
    const val TOUCH_HANDLER = 90

    const val COMPONENT_ID = 10
    const val CONTENT_OFFSET = 40
    const val CHILD_OFFSET = 2
    const val INNER_CHILD_OFFSET = 3
    const val STACK_ID = 500
    const val SIBLING_ID = 501
    const val TEXT_ID = 601
    const val MOVE_ID = 602
    const val VISIBILITY_ID = 603
    const val MOVE_NAME = "USER:move"
    const val VISIBILITY_NAME = "USER:visibility"

    /** The NaN bits that make a float word refer to a variable. */
    const val NAN_ID = 0x7fc00000

    val ZERO = RcFloatWord.literal(0f)

    fun Rect.cutBy(clip: Rect): Rect =
      Rect(
        maxOf(left, clip.left),
        maxOf(top, clip.top),
        minOf(right, clip.right),
        minOf(bottom, clip.bottom),
      )

    /** The nearest point of [box] to this one. */
    fun Offset.inside(box: Rect): Offset =
      Offset(
        x.coerceIn(box.left, maxOf(box.left, box.right - EDGE)),
        y.coerceIn(box.top, maxOf(box.top, box.bottom - EDGE)),
      )

    /** Compose's `isOutOfBounds`: the edge is still inside, and only touch has a reach (S3). */
    fun Rect.cancelsAt(point: Offset, mouse: Boolean): Boolean {
      val edge = if (mouse) this else grownToTouchTarget()
      return point.x < edge.left ||
        point.x > edge.right ||
        point.y < edge.top ||
        point.y > edge.bottom
    }

    /** Left and top edges are inside, right and bottom outside. */
    fun Rect.holds(point: Offset): Boolean =
      point.x >= left && point.x < right && point.y >= top && point.y < bottom
  }
}
