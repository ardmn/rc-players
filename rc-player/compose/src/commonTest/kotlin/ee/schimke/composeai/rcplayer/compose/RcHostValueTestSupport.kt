package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator

/** The bits AndroidX's `Utils.asNan(id)` ORs into an id to box it in a float (Utils.java:35). */
internal const val RC_NAN_BOXED_ID_BITS: Int = -0x800000

/** AndroidX `PaintBundle.LINEAR_GRADIENT` (PaintBundle.java:879), in the tag's high half. */
internal const val PAINT_LINEAR_GRADIENT_TYPE: Int = 0

/** AndroidX `RowLayout.START` (RowLayout.java:50); ColumnLayout and BoxLayout use the same. */
internal const val LAYOUT_START: Int = 1

/** A loop with no index variable: id 0 (LoopOperation.java:123). */
internal const val LOOP_NO_INDEX_VARIABLE: Int = 0

/** Opaque red, ARGB. */
internal const val OPAQUE_RED: Int = 0xffff0000.toInt()

/** AndroidX `RowLayout.TOP` (RowLayout.java:53); ColumnLayout and BoxLayout use the same. */
internal const val LAYOUT_TOP: Int = 4

/** The end of a container, a layout's content or a loop body: AndroidX `ContainerEnd`. */
internal val RC_CONTAINER_END: RcNoArg = RcNoArg(RcOpcodes.CONTAINER_END)

/**
 * A layout's animation id when it has no enter or exit animation, as AndroidX's
 * `RemoteComposeWriter.startBox` writes it (RemoteComposeWriter.java:4094 at 66ea9cc4).
 */
internal const val RC_NO_ANIMATION_ID: Int = -1

/** Opaque red, ARGB. */
internal const val RC_RED_ARGB: Int = 0xffff0000.toInt()

/** A solid [argb] background, as AndroidX's `RemoteModifier.background(Color)` writes it. */
internal fun rcSolidBackground(argb: Int): RcBackgroundModifier {
  val color = Color(argb)
  return rcSolidBackground(red = color.red, green = color.green, blue = color.blue)
}

/** An opaque solid background of [red], [green] and [blue] channels, each 0 to 1. */
internal fun rcSolidBackground(red: Float, green: Float, blue: Float): RcBackgroundModifier =
  RcBackgroundModifier(
    flags = 0,
    colorId = 0,
    reserved1 = 0,
    reserved2 = 0,
    red = RcFloatWord.literal(red),
    green = RcFloatWord.literal(green),
    blue = RcFloatWord.literal(blue),
    alpha = RcFloatWord.literal(1f),
    shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
  )

/** `PaintBundle` reads a paint command's type from its tag's high half: `cmd >> 16` (java:496). */
internal const val PAINT_TYPE_SHIFT: Int = 16

/** `Shader.TileMode.CLAMP`'s ordinal, the tile mode a gradient's last word holds. */
internal const val GRADIENT_TILE_CLAMP: Int = 0

/**
 * Android's text size before any is set: `SkFont`'s 12 px, kept by `Paint.setTextSize`
 * (Paint.cpp:1001).
 */
internal const val ANDROID_DEFAULT_TEXT_SIZE_PX: Float = 12f

/** The players' documented text-size cap: a glyph a million pixels tall is past any screen. */
internal const val TEXT_SIZE_CAP_PX: Float = 1_000_000f

/** The most bits a Compose `Constraints` gives one bounded axis (the other then gets 13). */
internal const val CONSTRAINTS_SIZE_BITS: Int = 18

/** A float's significand bits: past 2^24 it no longer holds every integer. */
internal const val FLOAT_SIGNIFICAND_BITS: Int = 24

/** Past `Int.MAX_VALUE`, which `roundToPx` and `toInt` cannot return. */
internal const val PAST_INT_FLOAT: Float = 3e9f

/** NaN and the infinities: the floats a host may write that no size or position allows. */
internal val NON_FINITE_FLOATS: List<Float> =
  listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)

/** One megabyte of chars, the size of the long host strings the players must render in time. */
internal const val MEGABYTE_CHARS: Int = 1 shl 20

/** A megabyte of one word: Skia's line breaker walks a word too long for a line once per line. */
internal val MEGABYTE_WORD: String = "x".repeat(MEGABYTE_CHARS)

/** A float word that reads variable [id], boxed as AndroidX's `Utils.asNan(id)` boxes it. */
internal fun rcFloatReference(id: Int): RcFloatWord = RcFloatWord(RC_NAN_BOXED_ID_BITS or id)

/** [name] as the host's unqualified name resolves: in [RcNamedVariable.USER_DOMAIN]. */
internal fun rcUserName(name: String): String = "${RcNamedVariable.USER_DOMAIN}:$name"

/** AndroidX `AnimatedFloatExpression.DIV` (AnimatedFloatExpression.java:47). */
internal val RC_EXPRESSION_DIVIDE: RcFloatWord =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4)

/** `0 / 0` in a float expression's postfix words: a NaN the document computes itself. */
internal val RC_NAN_EXPRESSION: List<RcFloatWord> =
  listOf(RcFloatWord.literal(0f), RcFloatWord.literal(0f), RC_EXPRESSION_DIVIDE)

/** `1 / 0` in a float expression's postfix words: a +infinity the document computes itself. */
internal val RC_INFINITY_EXPRESSION: List<RcFloatWord> =
  listOf(RcFloatWord.literal(1f), RcFloatWord.literal(0f), RC_EXPRESSION_DIVIDE)

/** Every draw command of this node and its descendants, parents first. */
internal fun RcNativeNodeSnapshot.allDrawCommands(): List<RcNativeDrawCommand> =
  commands + children.flatMap { it.allDrawCommands() }

/**
 * [leading] paint words, then a clamped linear gradient of [colors] at [stops] from [start] to
 * [end], word for word as AndroidX's `PaintBundle` reads one (PaintBundle.java:503-526).
 */
internal fun linearGradientPaint(
  colors: List<Int>,
  stops: List<RcFloatWord>,
  start: Pair<RcFloatWord, RcFloatWord>,
  end: Pair<RcFloatWord, RcFloatWord>,
  leading: List<Int> = emptyList(),
): RcPaintData {
  val tag = RcPaintBundleTags.GRADIENT or (PAINT_LINEAR_GRADIENT_TYPE shl PAINT_TYPE_SHIFT)
  val points = listOf(start.first, start.second, end.first, end.second).map { it.bits }
  return RcPaintData(
    leading +
      listOf(tag, colors.size) +
      colors +
      stops.size +
      stops.map { it.bits } +
      points +
      GRADIENT_TILE_CLAMP,
  )
}
