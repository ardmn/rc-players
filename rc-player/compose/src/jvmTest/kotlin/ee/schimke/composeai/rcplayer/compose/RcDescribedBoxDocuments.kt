package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.unit.DpRect
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier

/**
 * Layout documents whose boxes carry a content description, so a test reads a box's bounds through
 * the semantics tree, as AndroidX's `LayoutDimensionBehaviorTest` does.
 */
internal object RcDescribedBoxDocuments {
  /** The side of the document AndroidX's `buildDocument` writes (EmbeddedTestDocuments.kt:54). */
  const val DOCUMENT_SIDE = 100

  /** Added to a container's id for its content's id: no document here uses ids that high. */
  private const val CONTENT_ID_OFFSET = 1000

  /**
   * `CoreSemantics` with no role: AndroidX writes a null `mRole` as -1 (CoreSemantics.java:129).
   */
  private const val NO_ROLE = -1

  /** `CoreSemantics`' unset text and state description ids. */
  private const val NO_TEXT_ID = 0

  /** AndroidX's animation id for a layout with no enter or exit animation. */
  private const val NO_ANIMATION_ID = -1

  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

  /** A legacy [side]-pixel square document: [constants], then a root holding [content]. */
  fun document(
    content: List<RcOperation>,
    constants: List<RcOperation> = emptyList(),
    side: Int = DOCUMENT_SIDE,
  ): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = side, legacyHeight = side, modern = false),
      constants + listOf(RcRootLayout(1), RcLayoutContent(2)) + content + listOf(end, end),
    )

  /** A top-start box [id] with [modifiers] in wire order, holding [children]. */
  fun box(
    id: Int,
    modifiers: List<RcOperation>,
    children: List<RcOperation> = emptyList(),
  ): List<RcOperation> =
    container(id, RcBoxLayout(id, NO_ANIMATION_ID, LAYOUT_START, LAYOUT_TOP), modifiers, children)

  /** A top-start column [id] with [modifiers] in wire order, holding [children]. */
  fun column(id: Int, modifiers: List<RcOperation>, children: List<RcOperation>) =
    container(
      id,
      RcColumnLayout(id, NO_ANIMATION_ID, LAYOUT_START, LAYOUT_TOP, literal(0f)),
      modifiers,
      children,
    )

  /** A top-start row [id] with [modifiers] in wire order, holding [children]. */
  fun row(id: Int, modifiers: List<RcOperation>, children: List<RcOperation>) =
    container(
      id,
      RcRowLayout(id, NO_ANIMATION_ID, LAYOUT_START, LAYOUT_TOP, literal(0f)),
      modifiers,
      children,
    )

  private fun container(
    id: Int,
    layout: RcOperation,
    modifiers: List<RcOperation>,
    children: List<RcOperation>,
  ): List<RcOperation> =
    listOf(layout) +
      modifiers +
      RcLayoutContent(id + CONTENT_ID_OFFSET) +
      children +
      listOf(end, end)

  /** Semantics whose content description is the text [textId], for a box's modifiers. */
  fun describedAs(textId: Int): RcAccessibilitySemantics =
    RcAccessibilitySemantics(
      contentDescriptionId = textId,
      role = NO_ROLE,
      textId = NO_TEXT_ID,
      stateDescriptionId = NO_TEXT_ID,
      mode = RcAccessibilitySemantics.MODE_SET,
      enabled = true,
      clickable = false,
    )

  /** The text [textId] holding [description], which a [describedAs] names. */
  fun description(textId: Int, description: String): RcTextData = RcTextData(textId, description)

  /** A float [id] holding [initial] that a host writes as [name], in the user domain. */
  fun hostFloat(id: Int, name: String, initial: Float): List<RcOperation> =
    listOf(
      RcFloatConstant(id, literal(initial)),
      RcNamedVariable(id, RcNamedVariable.FLOAT_TYPE, rcUserName(name)),
    )

  fun width(type: Int, value: Float): RcWidthModifier = RcWidthModifier(type, literal(value))

  fun height(type: Int, value: Float): RcHeightModifier = RcHeightModifier(type, literal(value))

  /** AndroidX `RecordingModifier.width(width).height(height)`: an exact size. */
  fun exactSize(width: Float, height: Float): List<RcOperation> =
    listOf(width(RcDimensionType.EXACT, width), height(RcDimensionType.EXACT, height))

  /** AndroidX `RecordingModifier.fillMaxSize()`. */
  val fillMaxSize: List<RcOperation> =
    listOf(width(RcDimensionType.FILL, 1f), height(RcDimensionType.FILL, 1f))

  fun literal(value: Float): RcFloatWord = RcFloatWord.literal(value)
}

/** The bounds, in the root, of the node whose content description is [description]. */
@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.boundsOf(description: String): DpRect =
  onNodeWithContentDescription(description).getUnclippedBoundsInRoot()
