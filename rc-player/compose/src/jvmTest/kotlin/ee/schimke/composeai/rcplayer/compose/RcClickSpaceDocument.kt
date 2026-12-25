package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.height
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_SIDE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FRACTIONAL_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.START
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.TOP
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.blackBox
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.documentOf
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.touchDown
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

internal const val SCENE_SIDE = 320f

private const val RADIUS = 16f

private const val PARENT_INSET = 20f

private const val CHILD_SIDE = 40f

private const val CONTENT_HEIGHT = 300f

private const val TEXT_LINES = 15

private const val FONT_SIZE = 20f

private const val FONT_WEIGHT = 400f

private const val TEXT_COLOR = 0x00ffffff

/** CoreText property tags (RcFlatClickEdgeTest.text). */
private const val CORE_TEXT_COMPONENT_ID = 1

private const val CORE_TEXT_ANIMATION_ID = 2

private const val CORE_TEXT_COLOR = 3

private const val CORE_TEXT_FONT_SIZE = 5

/** Components are [HANDLERS] apart in ids and handlers. */
internal const val HANDLERS = 100

internal const val REPLACED = 1_000

private const val SIBLING_HANDLER = 50

private const val PARENT_HANDLER = 60

private const val CHILD_HANDLER = 70

internal const val TOUCH_HANDLER = 90

internal const val COMPONENT_ID = 10

private const val CONTENT_OFFSET = 40

private const val CHILD_OFFSET = 2

private const val INNER_CHILD_OFFSET = 3

private const val STACK_ID = 500

private const val SIBLING_ID = 501

private const val TEXT_ID = 601

private const val MOVE_ID = 602

private const val VISIBILITY_ID = 603

internal const val MOVE_NAME = "USER:move"

internal const val VISIBILITY_NAME = "USER:visibility"

/** The NaN bits that make a float word refer to a variable. */
private const val NAN_ID = 0x7fc00000

private val ZERO = RcFloatWord.literal(0f)

internal fun componentId(index: Int): Int = COMPONENT_ID + index * HANDLERS

internal fun handler(component: Int, click: Int): Int = component * HANDLERS + click + 1

/** The scene's document; [firstOnly] drops every click but the first, [after] is its change. */
internal fun documentFor(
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
          Step.OFFSET_FORWARD -> listOf(offset(SPACE_SHIFT))
          Step.OFFSET_BACK -> listOf(offset(-SPACE_SHIFT))
          Step.CLIP -> listOf(RcClipRectModifier)
          Step.ROUNDED_CLIP -> {
            val radius = RcFloatWord.literal(RADIUS)
            listOf(RcRoundedClipRectModifier(radius, radius, radius, radius))
          }
          Step.SCROLL -> listOf(RcScrollModifier(RcScrollModifier.VERTICAL, ZERO, ZERO, ZERO), END)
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
    if (scene.change == Change.HIDDEN) listOf(RcVisibilityModifier(VISIBILITY_ID)) else emptyList()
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
