package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRun
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRunOnPath
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationInventory
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout

/** One reason a document will not play on a [RcTargetProfile]. */
public data class RcProfileViolation(
  val kind: Kind,
  /** Index into [RcDocument.operations], or null for the header. */
  val operationIndex: Int?,
  /** The offending operation's opcode, or null for the header. */
  val opcode: Int?,
  val message: String,
) {
  public enum class Kind {
    /** The header declares a newer document API level than the target reads, or none it reads. */
    HEADER_API_LEVEL,

    /**
     * The header's form is one the target cannot read: a property header below level 6. Android
     * 16's platform player, the first at level 6, reads both forms.
     */
    HEADER_FORMAT,

    /** The target does not decode this operation at all. */
    UNSUPPORTED_OPERATION,

    /**
     * The target decodes the operation, but not under the API level and profiles the document's own
     * header declares — which is the set a player decodes it with.
     */
    UNDECLARED_OPERATION,

    /** A field the target only reads as a literal holds a variable reference. */
    DYNAMIC_VALUE,

    /** A float expression uses an operator added after the target's API level. */
    FLOAT_OPERATOR,

    /**
     * A size the document's header has in pixels, which the header form the target reads has in dp:
     * reported by [adaptTo] when it is a variable, which no display density can convert.
     */
    DENSITY_SCALED,

    /**
     * A `DrawContent` inside a component's `CanvasOperations` — what `drawWithContent`, and
     * `background` with a brush or painter, write. Android 16's player paints it by re-entering the
     * component's own paint, which runs the same operations again until the stack overflows and the
     * launcher's widget host dies. Draw in a canvas of its own under or over the content instead.
     */
    RECURSIVE_DRAW_CONTENT,

    /**
     * An expression reads a `ComponentValue` (a measured width or height) of a component inside a
     * state layout's branch. Android 16's player evaluates every branch's expressions, the hidden
     * ones too, and a hidden branch is never measured: the widget shows `FloatExpression[…] =
     * ([A_…] … ) len = 3` in its place. Compose capture writes one for each vector icon (its scale)
     * and each canvas that draws from its size. Collapse the state layout once its index is known
     * ([collapseConstantStateLayouts], as a widget bake does), or size the drawing without
     * measuring it.
     */
    MEASURED_IN_HIDDEN_BRANCH,

    /**
     * A form the target's API level has no reading for: a density behaviour other than the legacy
     * one in a header below level 8, scroll directions in a header below level 7, a path's winding
     * rule below level 7, a bitmap font's glyph spacing below level 8, a canvas the platform's
     * launcher player draws as nothing because its drawing is not in a `CanvasContent`. The
     * creation writer refuses the first three at those levels. [adaptTo] rewrites the last one and
     * leaves the others, which no rewrite keeps the meaning of. Also, among
     * [RcProfileAdaptation.notices] rather than the violations, a measure version newer than the
     * target lays documents out with.
     */
    UNSUPPORTED_FEATURE,
  }
}

/**
 * Everything in this document that [target] would reject or misread, in document order with the
 * header first. Empty means the document plays there.
 *
 * Checked: the header's API level and form; every operation against the target's operation set and
 * against the set the document's own header selects; and the extra limits AndroidX's API level 6
 * writer enforces — no variable image alpha or text size, and no float operators beyond level 6 —
 * and what Android 16 itself reads only as literals: paddings, and background and border colours
 * and sizes. At level 6, also a `DrawContent` inside `CanvasOperations`, which Android 16 paints
 * recursively until it overflows the stack, and an expression reading the measured size of a
 * component inside a state layout's branch, which Android 16 evaluates while the branch is hidden.
 *
 * `Skip` guards are not visible here: a decoded document has already resolved them for the player
 * that decoded it. Decode with [RcTargetProfile.decode] to validate what the target actually reads.
 */
public fun RcDocument.validateFor(target: RcTargetProfile): List<RcProfileViolation> =
  violationsFor(target).sortedBy { it.operationIndex ?: -1 }

private fun RcDocument.violationsFor(target: RcTargetProfile): List<RcProfileViolation> =
  buildList {
    val declaredLevel = header.apiLevel
    when {
      declaredLevel == null ->
        add(
          headerViolation(
            RcProfileViolation.Kind.HEADER_API_LEVEL,
            "Header version ${header.version.major}.${header.version.minor} names no API level " +
              "${target.name} reads",
          ),
        )
      declaredLevel > target.apiLevel ->
        add(
          headerViolation(
            RcProfileViolation.Kind.HEADER_API_LEVEL,
            "Header declares API level $declaredLevel; ${target.name} reads up to ${target.apiLevel}",
          ),
        )
    }
    if (target.apiLevel < 8 && header.densityBehavior != RcHeader.DENSITY_BEHAVIOR_LEGACY) {
      add(
        headerViolation(
          RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
          "Header declares density behaviour ${header.densityBehavior} (dp or pixels), which " +
            "${target.name} does not read below API level 8: it reads the legacy one, so each " +
            "size the document has in dp would draw in pixels",
        ),
      )
    }
    if (target.apiLevel < 7 && header.properties.any { it.key == RcHeader.DOC_SCROLL }) {
      add(
        headerViolation(
          RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
          "Header declares the root's scroll directions, which ${target.name} does not read " +
            "below API level 7: its fixed header has no properties to carry them",
        ),
      )
    }
    // Android 16's platform `Header.read` takes a major version carrying the property-header magic
    // as a property map, so from level 6 either form plays.
    if (target.apiLevel < 6 && header.modern) {
      add(
        headerViolation(
          RcProfileViolation.Kind.HEADER_FORMAT,
          "${target.name} reads only the fixed width/height header, not a property header",
        ),
      )
    }

    // The set a player decodes this document with: the one its own header selects — unless the
    // target brings a fixed set of its own, as the Wear player does, which no header changes.
    val declared =
      if (target.fixedOperations) target
      else RcTargetProfile.of(declaredLevel ?: target.apiLevel, header.profiles)
    operations.forEachIndexed { index, operation ->
      val opcode = operation.opcode
      when {
        opcode !in target.supportedOpcodes ->
          add(
            RcProfileViolation(
              RcProfileViolation.Kind.UNSUPPORTED_OPERATION,
              index,
              opcode,
              "${operationName(opcode)} is not supported by ${target.name}",
            ),
          )
        opcode !in declared.supportedOpcodes ->
          add(
            RcProfileViolation(
              RcProfileViolation.Kind.UNDECLARED_OPERATION,
              index,
              opcode,
              "${operationName(opcode)} is not decoded under the header's own " +
                "API level ${declared.apiLevel} and profiles 0x${declared.profiles.toString(16)}",
            ),
          )
      }
      addAll(literalFieldViolations(index, operation, target))
      addAll(levelFeatureViolations(index, operation, target))
      if (target.apiLevel <= 6) addAll(levelSixOperatorViolations(index, operation))
      if (
        target.readsLiteralTextColorsOnly &&
          operation is RcTextLayout &&
          operation.flags and RcTextLayout.FLAG_DYNAMIC_COLOR != 0
      ) {
        add(
          RcProfileViolation(
            RcProfileViolation.Kind.DYNAMIC_VALUE,
            index,
            opcode,
            "${operationName(opcode)}.color must be a literal on ${target.name}",
          ),
        )
      }
      // The platform's widget player fills the whole parent for a fraction given as a variable.
      if (target.readsLiteralFillFractionsOnly && operation.fillFraction?.isNaNEncoded == true) {
        add(
          RcProfileViolation(
            RcProfileViolation.Kind.DYNAMIC_VALUE,
            index,
            opcode,
            "${operationName(opcode)}.fraction must be a literal on ${target.name}",
          ),
        )
      }
      // AndroidX's CoreDocument layout managers (used by the platform launcher/notification
      // players, Wear widgets and the AndroidX View player) read `mSpacedBy` only as a literal
      // float: a variable id leaves NaN dimensions and breaks layout or downstream expressions.
      if (target.readsLiteralLayoutSpacingOnly && operation.layoutSpacing?.isNaNEncoded == true) {
        add(
          RcProfileViolation(
            RcProfileViolation.Kind.DYNAMIC_VALUE,
            index,
            opcode,
            "${operationName(opcode)}.spacedBy must be a literal on ${target.name}",
          ),
        )
      }
    }
    if (target.isLauncherWidget && target.apiLevel <= 7) addAll(canvasesWithoutContent(target))
    if (target.apiLevel <= 6) addAll(recursiveDrawContent(target))
    if (target.apiLevel <= 6) addAll(measuredInHiddenBranches(target))
  }

/** What the writer refuses below the API level that added it, found in one operation. */
private fun levelFeatureViolations(
  index: Int,
  operation: RcOperation,
  target: RcTargetProfile,
): List<RcProfileViolation> = buildList {
  fun unsupported(message: String) =
    add(
      RcProfileViolation(
        RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
        index,
        operation.opcode,
        "${operationName(operation.opcode)} $message on ${target.name}",
      ),
    )
  if (target.apiLevel < 7 && operation is RcPathData && operation.winding != 0) {
    unsupported("has a winding rule, which is not read before API level 7")
  }
  if (target.apiLevel < 8) {
    val spacing =
      when (operation) {
        is RcDrawBitmapFontTextRun -> operation.glyphSpacing
        is RcDrawBitmapFontTextRunOnPath -> operation.glyphSpacing
        is RcBitmapTextMeasure -> operation.glyphSpacing
        else -> null
      }
    if (spacing != null && spacing.bits != 0) {
      unsupported("has a glyph spacing, which is not read before API level 8")
    }
  }
}

/**
 * Every canvas whose drawing is not in a `CanvasContent`, on a launcher player up to API level 7:
 * Android 16's and 17's platform players draw such a canvas as nothing.
 */
private fun RcDocument.canvasesWithoutContent(target: RcTargetProfile): List<RcProfileViolation> =
  buildList {
    val tree = operationTree(operations) ?: return@buildList
    tree.forEach { root ->
      root.walk { node ->
        if (node.operation !is RcCanvasLayout) return@walk
        val layout =
          node.children.firstOrNull { it.operation is RcLayoutContent && it.isContainer }
            ?: return@walk
        if (layout.children.isEmpty() || layout.children.first().operation is RcCanvasContent) {
          return@walk
        }
        add(
          RcProfileViolation(
            RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
            node.start,
            node.operation.opcode,
            "${operationName(node.operation.opcode)} draws outside a CanvasContent, which " +
              "${target.name} draws as nothing",
          ),
        )
      }
    }
  }

/**
 * Every `DrawContent` nested in a `CanvasOperations` block: Android 16's `DrawContent.paint` calls
 * `LayoutComponent.drawContent`, which paints the component — and so this block — again.
 */
private fun RcDocument.recursiveDrawContent(target: RcTargetProfile): List<RcProfileViolation> =
  buildList {
    val tree = operationTree(operations) ?: return@buildList
    fun visit(node: RcOperationNode, inCanvasOperations: Boolean) {
      if (inCanvasOperations && node.operation.opcode == RcOpcodes.DRAW_CONTENT) {
        add(
          RcProfileViolation(
            RcProfileViolation.Kind.RECURSIVE_DRAW_CONTENT,
            node.start,
            node.operation.opcode,
            "DrawContent inside CanvasOperations (drawWithContent, or a brush or painter " +
              "background) repaints its component forever on ${target.name}",
          ),
        )
      }
      val nested = inCanvasOperations || node.operation.opcode == RcOpcodes.CANVAS_OPERATIONS
      node.children.forEach { visit(it, nested) }
    }
    tree.forEach { visit(it, false) }
  }

/**
 * Every operation that reads a `ComponentValue` measuring a component inside a branch of a state
 * layout with more than one branch, reported once per measured value at its first reader.
 */
private fun RcDocument.measuredInHiddenBranches(target: RcTargetProfile): List<RcProfileViolation> =
  buildList {
    val tree = operationTree(operations) ?: return@buildList
    val inBranch = BooleanArray(operations.size)
    val branchComponents = mutableSetOf<Int>()
    tree.forEach { root ->
      root.walk { node ->
        if (node.operation !is RcStateLayout) return@walk
        val branches = node.stateLayoutBranches() ?: return@walk
        if (branches.size < 2) return@walk
        branches.forEach { branch ->
          for (i in branch.start..branch.end) inBranch[i] = true
          branch.walk { it.operation.declaredComponentId()?.let(branchComponents::add) }
        }
      }
    }
    // What a ComponentValue measures is its componentId, wherever the operation sits; -1 means the
    // component it is written in, so its position decides.
    val measured =
      operations.withIndex().filter { (index, operation) ->
        operation is RcComponentValue &&
          if (operation.componentId == -1) inBranch[index]
          else operation.componentId in branchComponents
      }
    if (measured.isEmpty()) return@buildList
    for ((index, operation) in measured) {
      val id = (operation as RcComponentValue).valueId
      // Exact: an expression names an id as a NaN-boxed word. (The byte scan other edits use
      // over-reports, and path data is full of small numbers.)
      val reader =
        operations.indices.firstOrNull { reader ->
          val expression = operations[reader] as? RcFloatExpression ?: return@firstOrNull false
          expression.expression.any { it.referencedId == id }
        } ?: continue
      add(
        RcProfileViolation(
          RcProfileViolation.Kind.MEASURED_IN_HIDDEN_BRANCH,
          reader,
          operations[reader].opcode,
          "${operationName(operations[reader].opcode)} reads the measured size (id $id) of a " +
            "component inside a state layout branch, which ${target.name} evaluates while the " +
            "branch is hidden and unmeasured",
        ),
      )
    }
  }

/**
 * The fields a target reads only as literals holding a variable: float fields where
 * [RcTargetProfile.readsLiteralFloatFieldsOnly], modifier colour ids where
 * [RcTargetProfile.readsLiteralModifierColorsOnly]. What AndroidX's `WidgetsProfileWriterV6`
 * refuses, and Android 16 stores raw.
 */
private fun literalFieldViolations(
  index: Int,
  operation: RcOperation,
  target: RcTargetProfile,
): List<RcProfileViolation> = buildList {
  fun dynamic(field: String) =
    add(
      RcProfileViolation(
        RcProfileViolation.Kind.DYNAMIC_VALUE,
        index,
        operation.opcode,
        "${operationName(operation.opcode)}.$field must be a literal on ${target.name}",
      ),
    )
  val floats = target.readsLiteralFloatFieldsOnly
  val colors = target.readsLiteralModifierColorsOnly
  fun literals(vararg fields: Pair<String, RcFloatWord>) = fields.forEach { (field, value) ->
    if (floats && value.isNaNEncoded) dynamic(field)
  }
  when (operation) {
    is RcImageLayout -> literals("alpha" to operation.alpha)
    is RcTextLayout -> literals("fontSize" to operation.fontSize)
    // Android 16 stores these raw and never resolves a variable in them.
    is RcPaddingModifier ->
      literals(
        "left" to operation.left,
        "top" to operation.top,
        "right" to operation.right,
        "bottom" to operation.bottom,
      )
    // Android 16 reads the four words AndroidX now spends on flags and a colour id as a rectangle,
    // so a colour reference draws the zero RGBA written beside it: transparent.
    is RcBackgroundModifier -> {
      if (colors && operation.usesColorId) dynamic("colorId")
      literals(
        "red" to operation.red,
        "green" to operation.green,
        "blue" to operation.blue,
        "alpha" to operation.alpha,
      )
    }
    is RcBorderModifier -> {
      if (colors && operation.usesColorId) dynamic("colorId")
      literals(
        "borderWidth" to operation.borderWidth,
        "roundedCorner" to operation.roundedCorner,
        "red" to operation.red,
        "green" to operation.green,
        "blue" to operation.blue,
        "alpha" to operation.alpha,
      )
    }
    else -> Unit
  }
}

/** The float operators AndroidX's `WidgetsProfileWriterV6` refuses: those added after level 6. */
private fun levelSixOperatorViolations(
  index: Int,
  operation: RcOperation,
): List<RcProfileViolation> {
  if (operation !is RcFloatExpression) return emptyList()
  return operation.expression
    .mapNotNull { it.floatOperator() }
    .filter { it >= LEVEL_6_OPERATOR_LIMIT }
    .distinct()
    .map { operator ->
      RcProfileViolation(
        RcProfileViolation.Kind.FLOAT_OPERATOR,
        index,
        operation.opcode,
        "Float operator ${operator - FLOAT_OPERATOR_OFFSET} was added after API level 6",
      )
    }
}

/** The operator a NaN-encoded expression word names, or null for a literal or variable. */
private fun RcFloatWord.floatOperator(): Int? = referencedId?.takeIf { it > FLOAT_OPERATOR_OFFSET }

/** AndroidX `AnimatedFloatExpression.OFFSET`: operator ids start above it. */
private const val FLOAT_OPERATOR_OFFSET = 0x310_000

/** AndroidX `AnimatedFloatExpression.API_LEVEL6_MAX`, exclusive as its writer checks it. */
private const val LEVEL_6_OPERATOR_LIMIT = FLOAT_OPERATOR_OFFSET + 50

private fun headerViolation(kind: RcProfileViolation.Kind, message: String) =
  RcProfileViolation(kind, operationIndex = null, opcode = null, message = message)

internal fun operationName(opcode: Int): String =
  RcOperationInventory.byOpcode[opcode]?.constantName ?: "Opcode $opcode"
