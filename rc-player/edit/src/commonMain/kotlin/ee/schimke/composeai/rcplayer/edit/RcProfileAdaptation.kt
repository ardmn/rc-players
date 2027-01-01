package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentStart
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRemark
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode

/**
 * A `CoreText` an approximating [adaptTo] converted to `TextLayout`, and the typographic properties
 * it had to drop to do so (`letterSpacing`, `lineHeightMultiplier`, `fontAxis`, …).
 */
public data class RcTextApproximation(
  val componentId: Int,
  val textId: Int,
  val dropped: Set<String>,
)

/**
 * A rewrite [adaptTo] makes only when asked, because it changes what the document draws on the
 * target rather than only how it says it.
 */
public enum class RcApproximation {
  /**
   * `CoreText` becomes `TextLayout` even where that drops letter spacing, line height or font axes;
   * each drop is listed in [RcProfileAdaptation.approximations].
   */
  TEXT,

  /** `ColorTheme` becomes its recorded fallbacks, losing the device's system palette. */
  THEME_COLORS,

  /**
   * For a launcher widget target, the animation clock becomes the wall clock (the second of the
   * hour), which Android 16's player redraws for: see [animationTimeAsWallClock]. Repeating
   * animations keep playing; a one-shot animation plays at whatever point of the hour the widget is
   * shown. To keep one-shots, call [animationTimeAsWallClock] with the serving time before
   * adapting.
   */
  WALL_CLOCK_ANIMATION,

  /**
   * For a target whose player runs every click under the finger (Android 16's widget player), each
   * click that holds others is moved onto the parts without one, so a tap runs one: see
   * [innermostClicks]. The space no part covers stops answering the outer click, and a document
   * that means both to run loses the outer one there. Players after it run the innermost already.
   */
  INNERMOST_CLICK,
}

/** A document rewritten for a [RcTargetProfile], and what still keeps it from playing there. */
public data class RcProfileAdaptation(
  val document: RcDocument,
  /** [document]'s remaining violations — [validateFor] on the result. */
  val violations: List<RcProfileViolation>,
  /** What an approximating text conversion dropped, one entry per converted text. */
  val approximations: List<RcTextApproximation> = emptyList(),
) {
  /** Whether the adapted document plays on the target. */
  public val isPlayable: Boolean
    get() = violations.isEmpty()

  /**
   * What the target plays, but differently from a player that reads the document as written: a
   * header declaring a measure version newer than [RcTargetProfile.measureVersion], which [adaptTo]
   * keeps rather than rewrites, and which the target lays out under its own; and, for Android 16,
   * each `fillMaxWidth` or `fillMaxHeight` fraction, which it fills whole. These do not stop the
   * document playing ([isPlayable]); check the target's rendering where there are any. Set by
   * [adaptTo]; not part of [equals], and not carried by [copy].
   */
  public var notices: List<RcProfileViolation> = emptyList()
    internal set
}

/**
 * This document rewritten, where it can be without changing what it shows, to play on [target].
 *
 * Each rewrite is applied only when the target needs it:
 * - **Macros and referenced operations are inlined** for a target that decodes neither, by the
 *   player's own linker, so every call site becomes the operations it expands to. Not done for a
 *   document that also uses the legacy `ComponentStart`, which the linker unwraps.
 * - **`CoreText` becomes `TextLayout`** for a target without it, where the older component can say
 *   everything the text asks for: same text, colour, size, style, weight, family, alignment,
 *   overflow and line limit, with any `TextStyle` chain applied first. Text using letter spacing,
 *   line height, autosize, decoration, font axes or a line-breaking strategy stays `CoreText` and
 *   is reported. The two components still lay text out through different player code, so check a
 *   converted document's rendering on the target.
 * - **`ColorTheme` becomes its fallbacks** for a target without it, with
 *   [RcApproximation.THEME_COLORS], in theme sections where the target has them and as the dark
 *   fallback where it does not (Wear OS) — see [colorThemesAsFallbacks]. The system palette is
 *   lost; a `ColorTheme` that cannot be converted stays among the violations.
 * - **The animation clock becomes the wall clock** for a launcher widget target, with
 *   [RcApproximation.WALL_CLOCK_ANIMATION]: Android 16's player never redraws a document for
 *   `ANIMATION_TIME` alone, so such a widget draws once and freezes — see
 *   [animationTimeAsWallClock].
 * - **A canvas's drawing is put in a `CanvasContent`**, and the `ComponentValue`s of the canvas's
 *   size made to name it, for a target up to API level 7, as the creation writer writes a canvas
 *   there; a border is written in the legacy form there too. See `docs/design/VERSION_QUIRKS.md`.
 * - **`DrawTextOnCircle` is drawn a glyph at a time** for a target without a reader for it — every
 *   released AndroidX player — when its string is a constant: see [textOnCircleAsGlyphs]. The
 *   glyphs land where the operation puts them; only kerning between neighbours is lost.
 * - **Remarks are dropped** where the target does not decode them; they draw nothing.
 * - **A variable image alpha, text size, padding, or background or border colour or size is
 *   replaced by its value** below API level 7, where those fields must be literals, when the
 *   variable is a constant nothing can change. A constant colour reference becomes the literal RGBA
 *   Android 16 reads in its place, and a text's constant colour id the colour.
 * - **A variable `fillMaxWidth` or `fillMaxHeight` fraction is replaced by its value** for a
 *   launcher widget target, whose player fills the whole parent for a variable one, when nothing
 *   can change it. Android 16 fills the whole parent for any fraction, which is reported in
 *   [RcProfileAdaptation.notices].
 * - **A clip rounded by half its component's shorter side**, a circle or a pill, gets a radius
 *   larger than the component for a launcher widget target below API level 7, whose player reads a
 *   clip's radius before the component is measured and clips to a rectangle. It draws the same.
 * - **A weighted size is bounded at zero** for the same target, whose player otherwise gives it a
 *   negative one when its siblings don't fit, and moves them out of sight.
 * - **A literal offset is read from a constant** for a launcher widget target below API level 7,
 *   whose player takes both of its fields as ids. It draws the same.
 * - **A click that holds other clicks moves onto the parts without one** for a launcher widget
 *   target below API level 7, with [RcApproximation.INNERMOST_CLICK]: that player runs them all for
 *   one tap — see [innermostClicks].
 * - **The header is rewritten** to declare what the target reads: the fixed width/height form for
 *   level 6 (unless the document sizes itself in dp, which that form cannot say); for level 7 and
 *   above, the target's level and profile bits, but only when the header as written would select an
 *   operation set missing something the document uses. A property header that declares no measure
 *   version is given the target's ([RcTargetProfile.measureVersion]); a declared one is kept, and
 *   reported in [RcProfileAdaptation.notices] when it is newer than the target's.
 *
 * Anything left — an operation the target does not have, an operator it cannot evaluate — is
 * returned in [RcProfileAdaptation.violations] rather than guessed at, unless the overload taking
 * an [RcUnsupportedOperations] policy is told to remove or replace it. Bake host state and constant
 * state layouts first ([hardcodeNamedValues], [collapseConstantStateLayouts]); both can turn a
 * variable this pass must leave alone into a constant it can fold.
 */
public fun RcDocument.adaptTo(
  target: RcTargetProfile,
  approximateText: Boolean = false,
): RcProfileAdaptation =
  adaptTo(target, if (approximateText) setOf(RcApproximation.TEXT) else emptySet())

/** [adaptTo], also making the [approximations] asked for, each of which changes what is drawn. */
public fun RcDocument.adaptTo(
  target: RcTargetProfile,
  approximations: Set<RcApproximation>,
): RcProfileAdaptation = adaptTo(target, approximations, RcDisplay.DEFAULT)

/**
 * [adaptTo] for a document generated for one [display] — the density and font scale the client
 * reported when it asked for the document. The overloads without one assume [RcDisplay.DEFAULT];
 * [needsDisplay] says whether the result depends on it, and so whether to ask the client.
 *
 * Where the player reads a text size or padding only as a literal (below API level 7, or without
 * [RcPlayerFeature.VARIABLE_FLOAT_FIELDS]), the document's density and font-size expressions are
 * baked for [display] first ([hardcodeDensity]), so a `RemoteDensity.Host` document's sizes fold
 * into the literals that player needs. [display] also lets a level 7 header with legacy density
 * behaviour be rewritten to the level 6 form: that form makes Android 16 multiply border widths and
 * offsets by the density, which the level 7 form reads as pixels, so each is divided by [display]'s
 * density; going the other way, when a level 6 header is rewritten to level 7's, each is multiplied
 * by it. A variable one cannot be, and leaves the header as it is, reported.
 *
 * The result is right only on [display]: serve it to that client, not to others.
 */
public fun RcDocument.adaptTo(
  target: RcTargetProfile,
  approximations: Set<RcApproximation>,
  display: RcDisplay,
): RcProfileAdaptation = adaptTo(target, approximations, display, RcUnsupportedOperations.keep)

/**
 * [adaptTo], with each operation [target] still lacks after its own rewrites removed or replaced as
 * [unsupported] decides ([RcUnsupportedOperations.dropSilent], [RcUnsupportedOperations.removeAll],
 * or a policy of the caller's own). What the policy keeps is reported among the violations.
 */
public fun RcDocument.adaptTo(
  target: RcTargetProfile,
  approximations: Set<RcApproximation>,
  display: RcDisplay,
  unsupported: RcUnsupportedOperations,
): RcProfileAdaptation {
  val dropped = mutableListOf<RcTextApproximation>()
  val densityViolations = mutableListOf<RcProfileViolation>()
  val adapted =
    inlineStructuralOperations(target)
      .withoutDisabledWearRootAnimation(target)
      .coreTextAsTextLayout(target, RcApproximation.TEXT in approximations, dropped)
      .colorThemes(target, RcApproximation.THEME_COLORS in approximations)
      .wallClockAnimation(target, RcApproximation.WALL_CLOCK_ANIMATION in approximations)
      .textOnCircle(target)
      .dropRemarks(target)
      .rewriteUnsupported(target, unsupported)
      .canvasContentFor(target)
      .legacyBorders(target)
      .bakeDensity(target, display)
      .let {
        // CoreDocument layout managers (platform widgets, Wear widgets, AndroidX View player) read
        // layout spacing only as a literal float.
        if (target.readsLiteralLayoutSpacingOnly) {
          it.hardcodeLayoutSpacing(display.density, display.fontScale)
        } else {
          it
        }
      }
      .foldLiteralFields(target, display)
      .let { if (target.isAndroid16Widget) it.pillClipsAsLiterals().weightsFromZero() else it }
      .let {
        if (target.isAndroid16Widget && RcApproximation.INNERMOST_CLICK in approximations)
          it.innermostClicks()
        else it
      }
      .literalFillFractions(target, display)
      .literalTextColors(target)
      .headerFor(target, display, densityViolations)
      // After the header, whose level 6 form divides a literal offset by the density.
      .let { if (target.isAndroid16Widget) it.offsetsAsConstants() else it }
      .declareMeasureVersion(target)
  return RcProfileAdaptation(adapted, adapted.validateFor(target) + densityViolations, dropped)
    .apply {
      notices = listOfNotNull(measureVersionNotice(target)) + adapted.fillFractionNotices(target)
    }
}

/**
 * Wear's Rust player rejects a modifier on the root as a modifier on a non-layout component.
 * [withoutDefaultAnimations] inserts a disabled spec immediately after each layout start, including
 * the root. Omit just that root spec at playback so previously published documents work too.
 */
private fun RcDocument.withoutDisabledWearRootAnimation(target: RcTargetProfile): RcDocument {
  if (target.profiles and RcProfiles.WEAR_WIDGETS == 0) return this
  val root = operations.indexOfFirst { it is RcRootLayout }
  if (root < 0) return this
  val spec = operations.getOrNull(root + 1) as? RcAnimationSpec ?: return this
  if (spec.isEnabled) return this
  return copy(operations = operations.toMutableList().apply { removeAt(root + 1) })
}

/**
 * [this] with its header declaring [target]'s [RcTargetProfile.measureVersion], when it declares
 * none and has properties to declare it in, so that players with different defaults — the CMP
 * player and androidx-main (5) against released AndroidX players and the platform's (4) — lay it
 * out the same way. A declared version is never changed: one newer than the target's is reported by
 * [measureVersionNotice] instead. A fixed level 6 header has no properties to carry it.
 */
private fun RcDocument.declareMeasureVersion(target: RcTargetProfile): RcDocument {
  if (!header.modern || header.declaredMeasureVersion != null) return this
  return copy(
    header =
      header.copy(
        properties =
          header.properties +
            RcHeaderProperty(
              RcHeader.FEATURE_MEASURE_VERSION,
              RcHeaderValue.IntValue(target.measureVersion),
            ),
      ),
  )
}

/**
 * A document declaring a measure version newer than [target] has — version 5 on a launcher or Wear
 * widget player — is laid out by the target under its own measure, so its modifier order, weights
 * and spacing can come out differently there. [adaptTo] keeps the declared version rather than
 * misstating it, and reports it.
 */
private fun RcDocument.measureVersionNotice(target: RcTargetProfile): RcProfileViolation? {
  val declared = header.declaredMeasureVersion ?: return null
  if (declared <= target.measureVersion) return null
  return RcProfileViolation(
    RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
    null,
    null,
    "Header declares measure version $declared; ${target.name} lays documents out with measure " +
      "version ${target.measureVersion}, so modifier order, weights and spacing can differ there",
  )
}

/**
 * The display a document is generated for, as the client reports it — the hint to request when
 * [needsDisplay] says a document's adaptation depends on it.
 */
public data class RcDisplay(
  /** Device pixels per dp. */
  val density: Float,
  /** The user's text scale, by which the host's default text size grows. */
  val fontScale: Float = 1f,
) {
  init {
    require(density.isFinite() && density > 0f) { "density must be positive: $density" }
    require(fontScale.isFinite() && fontScale > 0f) { "fontScale must be positive: $fontScale" }
  }

  public companion object {
    /**
     * What [adaptTo] assumes when the client did not say: a 420dpi phone (density 2.625) at the
     * default text size. Close for most phones; ask the client ([needsDisplay]) where it matters.
     */
    public val DEFAULT: RcDisplay = RcDisplay(density = 2.625f)
  }
}

/**
 * Whether adapting this document to [target] depends on the display it is served to: whether
 * [adaptTo] would bake the display's density into it, or convert sizes by it. When true, generate
 * it per client from the density and font scale the client reports; when false, one adaptation
 * serves every display.
 */
public fun RcDocument.needsDisplay(target: RcTargetProfile): Boolean {
  // Check the same expanded operations that adaptTo bakes for the display.
  val expanded = inlineStructuralOperations(target)
  if (expanded.literalsReadDisplay(target)) return true
  val operations = expanded.operations
  val readsDensity = operations.any { operation ->
    operation is RcFloatExpression &&
      operation.expression.any { it.referencedId in DISPLAY_VARIABLES }
  }
  if (target.readsLiteralFloatFieldsOnly && readsDensity) return true
  // A dp size, or a field that is the density itself.
  val onOneDisplay = expanded.foldLiteralFields(target, RcDisplay(density = 1f))
  if (onOneDisplay != expanded.foldLiteralFields(target, RcDisplay(density = 2f))) return true
  val converted =
    if (target.apiLevel >= 7) !header.modern && modernHeader(header, target, operations).modern
    else legacyHeader(header) != header
  if (!converted) return false
  return operations.any { operation ->
    when (operation) {
      is RcBorderModifier -> operation.borderWidth.bits != 0
      is RcOffsetModifier -> operation.x.bits != 0 || operation.y.bits != 0
      else -> false
    }
  }
}

private val DISPLAY_VARIABLES = setOf(RcSystemVariables.DENSITY, RcSystemVariables.FONT_SIZE)

private fun RcDocument.bakeDensity(target: RcTargetProfile, display: RcDisplay): RcDocument =
  if (!target.readsLiteralFloatFieldsOnly) this
  else hardcodeDensity(display.density, display.fontScale)

private fun RcDocument.colorThemes(target: RcTargetProfile, approximate: Boolean): RcDocument {
  if (!approximate || RcOpcodes.COLOR_THEME in target.supportedOpcodes) return this
  return colorThemesAsFallbacks(
    fixedTheme = if (RcOpcodes.THEME in target.supportedOpcodes) null else RcTheme.DARK,
  )
}

private fun RcDocument.textOnCircle(target: RcTargetProfile): RcDocument =
  if (
    RcOpcodes.DRAW_TEXT_ON_CIRCLE in target.supportedOpcodes ||
      !target.supportedOpcodes.containsAll(TEXT_ON_CIRCLE_GLYPH_OPCODES)
  ) {
    this
  } else {
    textOnCircleAsGlyphs()
  }

/** What [textOnCircleAsGlyphs] draws with. */
private val TEXT_ON_CIRCLE_GLYPH_OPCODES =
  setOf(
    RcOpcodes.DATA_TEXT,
    RcOpcodes.TEXT_MEASURE,
    RcOpcodes.ANIMATED_FLOAT,
    RcOpcodes.MATRIX_SAVE,
    RcOpcodes.MATRIX_ROTATE,
    RcOpcodes.MATRIX_SCALE,
    RcOpcodes.MATRIX_RESTORE,
    RcOpcodes.DRAW_TEXT_ANCHOR,
  )

private fun RcDocument.wallClockAnimation(
  target: RcTargetProfile,
  approximate: Boolean,
): RcDocument = if (approximate && target.isLauncherWidget) animationTimeAsWallClock() else this

/** Whether [this] is played by the Android platform's launcher widget player. */
internal val RcTargetProfile.isLauncherWidget: Boolean
  get() = apiLevel <= 6 || profiles and RcProfiles.WIDGETS != 0

/**
 * Whether a field [adaptTo] makes a literal for [target], a layout's spacing or a fill fraction,
 * comes out differently on different displays: a variable no display-free reading fixes, which one
 * display's density does.
 */
private fun RcDocument.literalsReadDisplay(target: RcTargetProfile): Boolean {
  fun RcOperation.variables(): List<Int> =
    listOfNotNull(
        layoutSpacing.takeIf { target.readsLiteralLayoutSpacingOnly },
        fillFraction.takeIf { target.readsLiteralFillFractionsOnly },
      )
      .filter { it.isNaNEncoded }
      .mapNotNull { it.referencedId }
  if (operations.none { it.variables().isNotEmpty() }) return false
  val fixed = RcValueAnalysis(operations)
  val display = RcDisplay.DEFAULT
  val baked = RcValueAnalysis(hardcodeDensity(display.density, display.fontScale).operations)
  return operations.withIndex().any { (index, operation) ->
    operation.variables().any { id ->
      fixed.float(id, at = index) == null && baked.float(id, at = index) != null
    }
  }
}

private val STRUCTURAL_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.MACRO_DEFINE,
    RcOpcodes.MACRO_CALL,
    RcOpcodes.MACRO_FOR_EACH,
    RcOpcodes.REFERENCED_OPERATIONS,
    RcOpcodes.INCLUDE_REFERENCED_OPERATIONS,
  )

private fun RcDocument.inlineStructuralOperations(target: RcTargetProfile): RcDocument {
  val used = operations.mapTo(mutableSetOf()) { it.opcode } intersect STRUCTURAL_OPCODES
  if (used.isEmpty() || used.all { it in target.supportedOpcodes }) return this
  if (operations.any { it is RcComponentStart }) return this
  val linked = runCatching { RcDocumentLinker.link(this) }.getOrNull() ?: return this
  val flat = buildList {
    fun flatten(node: RcLinkedNode) {
      when (node) {
        is RcLinkedNode.Operation -> {
          add(node.operation)
          // A vendor's container is linked as itself, then what its body expanded to.
          if (node.operation is RcExtensionOperation && node.operation.startsContainer) {
            add(RcNoArg(RcOpcodes.CONTAINER_END))
          }
        }
        is RcLinkedNode.Container -> {
          add(node.operation)
          node.children.forEach(::flatten)
          add(RcNoArg(RcOpcodes.CONTAINER_END))
        }
      }
    }
    linked.operations.forEach(::flatten)
  }
  return copy(operations = flat)
}

private fun RcDocument.dropRemarks(target: RcTargetProfile): RcDocument =
  if (RcOpcodes.REM in target.supportedOpcodes || operations.none { it is RcRemark }) this
  else copy(operations = operations.filterNot { it is RcRemark })

private fun RcDocument.foldLiteralFields(
  target: RcTargetProfile,
  display: RcDisplay,
): RcDocument {
  val floats = target.readsLiteralFloatFieldsOnly
  val colors = target.readsLiteralModifierColorsOnly
  if (!floats && !colors) return this
  val values = RcValueAnalysis(operations)
  var changed = false
  fun RcFloatWord.literalAt(index: Int): RcFloatWord {
    if (!floats) return this
    val id = referencedId?.takeIf { isNaNEncoded } ?: return this
    // A field that is the density itself (a padding of 1 dp): [bakeDensity] writes in expressions.
    if (id == RcSystemVariables.DENSITY) {
      changed = true
      return RcFloatWord.literal(display.density)
    }
    return values.float(id, at = index)?.also { changed = true } ?: this
  }
  // A dp size, a kind Android 16 doesn't have: it leaves the component unmeasured, and what reads
  // its size fails the document. Its pixels on this display, or the same dp where the header the
  // target gets has exact sizes in dp.
  val written = if (target.apiLevel >= 7) header else legacyHeader(header)
  val unit = if (written.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) 1f else display.density
  fun size(type: Int, value: RcFloatWord, index: Int): Pair<Int, RcFloatWord>? {
    if (!floats || type != RcDimensionType.EXACT_DP) return null
    val literal = value.literalAt(index)
    if (literal.isNaNEncoded) return null
    changed = true
    return RcDimensionType.EXACT to RcFloatWord.literal(literal.value * unit)
  }
  // A colour reference Android 16 would read as a rectangle, inlined as the literal RGBA it reads.
  fun literalColor(flags: Int, colorId: Int, index: Int): LiteralColor {
    val argb =
      if (!colors || flags and COLOR_REFERENCE == 0) null else values.color(colorId, at = index)
    if (argb == null) return LiteralColor(flags, colorId, null)
    changed = true
    val rgba = listOf(16, 8, 0, 24).map { RcFloatWord.literal(((argb ushr it) and 0xff) / 255f) }
    return LiteralColor(flags and COLOR_REFERENCE.inv(), 0, rgba)
  }
  val rewritten = operations.mapIndexed { index, operation ->
    when (operation) {
      is RcImageLayout -> operation.copy(alpha = operation.alpha.literalAt(index))
      is RcTextLayout -> operation.copy(fontSize = operation.fontSize.literalAt(index))
      is RcWidthModifier ->
        size(operation.type, operation.value, index)?.let { (type, value) ->
          RcWidthModifier(type, value)
        } ?: operation
      is RcHeightModifier ->
        size(operation.type, operation.value, index)?.let { (type, value) ->
          RcHeightModifier(type, value)
        } ?: operation
      is RcPaddingModifier ->
        operation.copy(
          left = operation.left.literalAt(index),
          top = operation.top.literalAt(index),
          right = operation.right.literalAt(index),
          bottom = operation.bottom.literalAt(index),
        )
      is RcBackgroundModifier -> {
        val color = literalColor(operation.flags, operation.colorId, index)
        val (red, green, blue, alpha) =
          color.rgba ?: listOf(operation.red, operation.green, operation.blue, operation.alpha)
        operation.copy(
          flags = color.flags,
          colorId = color.colorId,
          red = red.literalAt(index),
          green = green.literalAt(index),
          blue = blue.literalAt(index),
          alpha = alpha.literalAt(index),
        )
      }
      is RcBorderModifier -> {
        val color = literalColor(operation.flags, operation.colorId, index)
        val (red, green, blue, alpha) =
          color.rgba ?: listOf(operation.red, operation.green, operation.blue, operation.alpha)
        operation.copy(
          flags = color.flags,
          colorId = color.colorId,
          borderWidth = operation.borderWidth.literalAt(index),
          roundedCorner = operation.roundedCorner.literalAt(index),
          red = red.literalAt(index),
          green = green.literalAt(index),
          blue = blue.literalAt(index),
          alpha = alpha.literalAt(index),
        )
      }
      else -> operation
    }
  }
  return if (changed) copy(operations = rewritten) else this
}

/**
 * Each `TextLayout` whose colour is an id ([RcTextLayout.FLAG_DYNAMIC_COLOR]) the colour nothing
 * can change, for a target that [reads only literals][RcTargetProfile.readsLiteralTextColorsOnly]:
 * the colour itself, and the flag cleared.
 */
private fun RcDocument.literalTextColors(target: RcTargetProfile): RcDocument {
  if (!target.readsLiteralTextColorsOnly) return this
  val values = RcValueAnalysis(operations)
  val dynamic = RcTextLayout.FLAG_DYNAMIC_COLOR shl 16
  var changed = false
  val rewritten = operations.mapIndexed { index, operation ->
    if (operation !is RcTextLayout || operation.textAlignAndFlags and dynamic == 0) {
      return@mapIndexed operation
    }
    val argb = values.color(operation.color, at = index) ?: return@mapIndexed operation
    changed = true
    operation.copy(color = argb, textAlignAndFlags = operation.textAlignAndFlags and dynamic.inv())
  }
  return if (changed) copy(operations = rewritten) else this
}

/**
 * Each `fillMaxWidth(fraction)` and `fillMaxHeight(fraction)` whose fraction is a variable nothing
 * can change, for a target that
 * [reads only literals][RcTargetProfile.readsLiteralFillFractionsOnly]: the fraction itself.
 */
private fun RcDocument.literalFillFractions(
  target: RcTargetProfile,
  display: RcDisplay,
): RcDocument {
  if (!target.readsLiteralFillFractionsOnly) return this
  if (operations.none { it.fillFraction?.isNaNEncoded == true }) return this
  // Baking only changes expression operands, so each operation keeps its index.
  val values = RcValueAnalysis(hardcodeDensity(display.density, display.fontScale).operations)
  var changed = false
  val rewritten = operations.mapIndexed { index, operation ->
    val id = operation.fillFraction?.takeIf { it.isNaNEncoded }?.referencedId
    val literal = id?.let { values.float(it, at = index) }?.takeUnless { it.isNaNEncoded }
    if (literal == null) return@mapIndexed operation
    changed = true
    when (operation) {
      is RcWidthModifier -> operation.copy(value = literal)
      is RcHeightModifier -> operation.copy(value = literal)
      else -> operation
    }
  }
  return if (changed) copy(operations = rewritten) else this
}

/**
 * Each size filling a fraction of its parent, for a target that fills the whole of it
 * ([RcTargetProfile.ignoresFillFractions]). No rewrite says the same there: a weighted row or a
 * canvas does.
 */
private fun RcDocument.fillFractionNotices(target: RcTargetProfile): List<RcProfileViolation> =
  if (!target.ignoresFillFractions) emptyList()
  else
    operations.mapIndexedNotNull { index, operation ->
      if (operation.fillFraction?.takeUnless { it.value == 1f } == null) {
        return@mapIndexedNotNull null
      }
      RcProfileViolation(
        RcProfileViolation.Kind.UNSUPPORTED_FEATURE,
        index,
        operation.opcode,
        "${operationName(operation.opcode)}.fraction is ignored on ${target.name}, which fills " +
          "the whole parent; use a weighted row or column, or a canvas",
      )
    }

/**
 * The fraction of its parent a size fills, or null for anything else, a plain NaN (the whole
 * parent, with no fraction given) included.
 */
internal val RcOperation.fillFraction: RcFloatWord?
  get() =
    when (this) {
      is RcWidthModifier -> value.takeIf { type == RcDimensionType.FILL }
      is RcHeightModifier -> value.takeIf { type == RcDimensionType.FILL }
      else -> null
    }?.takeUnless { it.referencedId == 0 }

private const val COLOR_REFERENCE = RcBackgroundModifier.COLOR_REFERENCE_FLAG

private class LiteralColor(val flags: Int, val colorId: Int, val rgba: List<RcFloatWord>?)

private fun RcDocument.headerFor(
  target: RcTargetProfile,
  display: RcDisplay,
  violations: MutableList<RcProfileViolation>,
): RcDocument {
  if (target.apiLevel >= 7) {
    val rewritten = modernHeader(header, target, operations).launcherFeatures(target)
    if (rewritten == header) return this
    // A level 6 header read as level 7's: its border widths and offsets, in dp, become pixels.
    if (!header.modern && rewritten.modern) {
      val scaled = densityScaledAsModern(display, violations) ?: return this
      return scaled.copy(header = rewritten)
    }
    return copy(header = rewritten)
  }
  val rewritten = legacyHeader(header)
  if (rewritten == header) return copy(header = header.launcherFeatures(target))
  val scaled = densityScaledAsLegacy(display, violations) ?: return this
  return scaled.copy(header = rewritten)
}

/**
 * [this] for a launcher player of [target]: paint measuring off. AndroidX's default measures during
 * paint, so a launcher's view, resized to a new cell and played again, paints blank; every launcher
 * capture profile writes `FEATURE_PAINT_MEASURE = 0` for it (`RcCaptureProfiles`), and a header
 * that has a say keeps it. A level 6 header has no properties to carry it.
 */
private fun RcHeader.launcherFeatures(target: RcTargetProfile): RcHeader {
  if (!target.isLauncherWidget || !modern) return this
  if (properties.any { it.key == RcHeader.FEATURE_PAINT_MEASURE }) return this
  return copy(
    properties =
      properties + RcHeaderProperty(RcHeader.FEATURE_PAINT_MEASURE, RcHeaderValue.IntValue(0)),
  )
}

/**
 * This document's border widths and offsets as the level 7 header form reads them: pixels, where a
 * level 6 header has them in dp and its players multiply them by the density. Each literal is
 * multiplied by [display]'s density; null, with the reason in [violations], when one is a variable.
 */
private fun RcDocument.densityScaledAsModern(
  display: RcDisplay,
  violations: MutableList<RcProfileViolation>,
): RcDocument? {
  val scaled = mutableListOf<RcOperation>()
  operations.forEachIndexed { index, operation ->
    val fields =
      when (operation) {
        is RcBorderModifier -> listOf("borderWidth" to operation.borderWidth)
        is RcOffsetModifier -> listOf("x" to operation.x, "y" to operation.y)
        else -> {
          scaled += operation
          return@forEachIndexed
        }
      }
    val unscalable = fields.filter { (_, word) -> word.bits != 0 && word.isNaNEncoded }
    unscalable.forEach { (field, _) ->
      violations +=
        RcProfileViolation(
          RcProfileViolation.Kind.DENSITY_SCALED,
          index,
          operation.opcode,
          "${operationName(operation.opcode)}.$field is in dp here and in pixels at API level 7, " +
            "so it must be a literal",
        )
    }
    if (unscalable.isNotEmpty()) {
      scaled += operation
      return@forEachIndexed
    }
    fun RcFloatWord.inPixels() =
      if (bits == 0) this else RcFloatWord.literal(value * display.density)
    scaled +=
      when (operation) {
        is RcBorderModifier -> operation.copy(borderWidth = operation.borderWidth.inPixels())
        is RcOffsetModifier ->
          operation.copy(x = operation.x.inPixels(), y = operation.y.inPixels())
        else -> operation
      }
  }
  return if (violations.isEmpty()) copy(operations = scaled) else null
}

/**
 * This document's border widths and offsets as the level 6 header form reads them: a level 7 header
 * with legacy density behaviour has them in pixels, and Android 16 multiplies them by the density.
 * Each literal is divided by [display]'s density; null, with the reason in [violations], when one
 * is a variable.
 */
private fun RcDocument.densityScaledAsLegacy(
  display: RcDisplay,
  violations: MutableList<RcProfileViolation>,
): RcDocument? {
  val scaled = mutableListOf<RcOperation>()
  operations.forEachIndexed { index, operation ->
    val fields =
      when (operation) {
        is RcBorderModifier -> listOf("borderWidth" to operation.borderWidth)
        is RcOffsetModifier -> listOf("x" to operation.x, "y" to operation.y)
        else -> {
          scaled += operation
          return@forEachIndexed
        }
      }
    val unscalable = fields.filter { (_, word) -> word.bits != 0 && word.isNaNEncoded }
    unscalable.forEach { (field, _) ->
      violations +=
        RcProfileViolation(
          RcProfileViolation.Kind.DENSITY_SCALED,
          index,
          operation.opcode,
          "${operationName(operation.opcode)}.$field is in pixels here and in dp on API level 6, " +
            "so it must be a literal",
        )
    }
    if (unscalable.isNotEmpty()) {
      scaled += operation
      return@forEachIndexed
    }
    fun RcFloatWord.inDp() = if (bits == 0) this else RcFloatWord.literal(value / display.density)
    scaled +=
      when (operation) {
        is RcBorderModifier -> operation.copy(borderWidth = operation.borderWidth.inDp())
        is RcOffsetModifier -> operation.copy(x = operation.x.inDp(), y = operation.y.inDp())
        else -> operation
      }
  }
  return if (violations.isEmpty()) copy(operations = scaled) else null
}

/** The fixed level 6 header, or [header] itself when it says something that form cannot. */
private fun legacyHeader(header: RcHeader): RcHeader {
  if (!header.modern) return header
  if (header.densityBehavior != RcHeader.DENSITY_BEHAVIOR_LEGACY) return header
  // The fixed form has no properties to carry the root's scroll directions: keep the header that
  // does, reported by [validateFor], rather than drop them.
  if (header.properties.any { it.key == RcHeader.DOC_SCROLL }) return header
  return RcHeader(
    version = RcVersion(1, 0, 0),
    legacyWidth = header.width,
    legacyHeight = header.height,
    legacyCapabilities = 0,
    modern = false,
  )
}

/**
 * [header], re-declared only where a player reading it would decode the document wrongly: when it
 * names an API level newer than [target] reads, selects an operation set missing operations the
 * document uses and [target] has, or names another player's profile than [target]'s. The
 * re-declaration names [target]'s profile bits, at the document's own level where that is at least
 * 7 and no newer than [target]'s.
 */
private fun modernHeader(
  header: RcHeader,
  target: RcTargetProfile,
  operations: List<RcOperation>,
): RcHeader {
  val declaredLevel = header.apiLevel
  val tooNew = declaredLevel == null || declaredLevel > target.apiLevel
  val declared = RcTargetProfile.of(declaredLevel ?: target.apiLevel, header.profiles)
  val undeclared =
    !target.fixedOperations &&
      operations.any {
        it.opcode in target.supportedOpcodes && it.opcode !in declared.supportedOpcodes
      }
  // A header naming another player's profile (AndroidX's, over a launcher target) is read by the
  // target under bits it may not know: the writer declares the target's own.
  val declaredPlayer = header.profiles and PLAYER_PROFILES
  val foreign = declaredPlayer != 0 && declaredPlayer != target.profiles and PLAYER_PROFILES
  if (!tooNew && !undeclared && !foreign) return header
  val level =
    if (declaredLevel == null || declaredLevel < 7) target.apiLevel
    else minOf(declaredLevel, target.apiLevel)
  val profiles = RcHeaderProperty(DOC_PROFILES, RcHeaderValue.IntValue(target.profiles))
  val properties =
    if (header.modern) header.properties.filterNot { it.key == DOC_PROFILES } + profiles
    else
      listOf(
        RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(header.width)),
        RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(header.height)),
        profiles,
      )
  return RcHeader(version = versionFor(level), properties = properties, modern = true)
}

/** The [RcProfiles] bits that name a player, as against those that add operations to one. */
private const val PLAYER_PROFILES: Int =
  RcProfiles.WIDGETS or RcProfiles.ANDROIDX or RcProfiles.ANDROID_NATIVE or RcProfiles.WEAR_WIDGETS

private fun versionFor(apiLevel: Int): RcVersion = RcVersion(1, apiLevel - 6, 0)
