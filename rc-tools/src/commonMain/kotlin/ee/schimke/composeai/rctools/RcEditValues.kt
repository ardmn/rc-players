package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/**
 * This document with the color each text, background and border has at first in [theme] written in
 * it. A widget's player on Android 16 takes only a color there, and shows nothing for a value.
 */
internal fun RcDocument.firstColors(theme: Int): RcDocument {
  val state =
    copy(operations = values()).let { values ->
      // Made of the whole document, which has the first value of what a touch changes.
      RcPlayerState(this).also {
        it.applyContentStateOperations(RcDocumentLinker.link(values).operations, theme)
      }
    }
  return copy(
    operations =
      operations.map { operation ->
        when {
          operation is RcTextLayout && operation.flags and RcTextLayout.FLAG_DYNAMIC_COLOR != 0 ->
            operation.copy(
              color = state.color(operation.color),
              textAlignAndFlags =
                operation.textAlignAndFlags xor (RcTextLayout.FLAG_DYNAMIC_COLOR shl 16),
            )
          operation is RcBackgroundModifier && operation.usesColorId -> {
            val color = Channels(state.color(operation.colorId))
            operation.copy(
              flags = operation.flags xor RcBackgroundModifier.COLOR_REFERENCE_FLAG,
              colorId = 0,
              red = color.red,
              green = color.green,
              blue = color.blue,
              alpha = color.alpha,
            )
          }
          operation is RcBorderModifier && operation.usesColorId -> {
            val color = Channels(state.color(operation.colorId))
            operation.copy(
              flags = operation.flags xor RcBackgroundModifier.COLOR_REFERENCE_FLAG,
              colorId = 0,
              red = color.red,
              green = color.green,
              blue = color.blue,
              alpha = color.alpha,
            )
          }
          else -> operation
        }
      },
  )
}

/**
 * The operations that define values, without the containers they are in. A theme's marker holds
 * until the end of its container, so where one ends, the theme around it is marked again.
 */
private fun RcDocument.values(): List<RcOperation> = buildList {
  val around = ArrayDeque<Int>()
  var theme = RcTheme.UNSPECIFIED
  for (operation in operations) {
    if (operation.opcode in RcOpcodes.CONTAINER_STARTS) around.addLast(theme)
    if (operation.opcode == RcOpcodes.CONTAINER_END) {
      val before = around.removeLastOrNull() ?: theme
      if (before != theme) add(RcTheme(before))
      theme = before
    }
    if (operation is RcTheme) theme = operation.theme
    if (operation.isValue || operation is RcColorTheme || operation is RcTheme) add(operation)
  }
}

/** An ARGB color as the four numbers a modifier holds. */
private class Channels(argb: Int) {
  val alpha = channel(argb ushr 24)
  val red = channel(argb ushr 16)
  val green = channel(argb ushr 8)
  val blue = channel(argb)

  private fun channel(bits: Int) = RcFloatWord.literal((bits and 0xff) / 255f)
}

/**
 * This document with no square root of a number below zero. Android 16 works expressions out before
 * the layout, when every size is 0; one that is then not a number makes the next expression that
 * reads it fail, which shows an error sign in place of the widget.
 */
internal fun RcDocument.guardedRoots(): RcDocument =
  copy(
    operations =
      operations.map { operation ->
        if (operation !is RcFloatExpression || ROOT !in operation.expression) operation
        else {
          operation.copy(
            expression =
              operation.expression.flatMapIndexed { i, word ->
                val guarded =
                  i > 1 && operation.expression[i - 1] == MAX && operation.expression[i - 2] == ZERO
                if (word == ROOT && !guarded) listOf(ZERO, MAX, ROOT) else listOf(word)
              },
          )
        }
      },
  )

private val ZERO = RcFloatWord.literal(0f)

private val MAX = operatorWord("max")

private val ROOT = operatorWord("sqrt")

/**
 * The operations that size a component by the size of another. A widget is laid out once, and on
 * Android 16 that is before any size is known, so what they size comes out empty.
 */
internal fun RcDocument.sizedBySizes(): List<Int> {
  val measured = operations.filterIsInstance<RcComponentValue>().map { it.valueId }.toMutableSet()
  if (measured.isEmpty()) return emptyList()
  fun RcFloatWord.isMeasured() = referencedId?.let { it in measured } == true
  do {
    val more =
      operations.filterIsInstance<RcFloatExpression>().filter { expression ->
        expression.id !in measured && expression.expression.any { it.isMeasured() }
      }
    measured += more.map { it.id }
  } while (more.isNotEmpty())
  return operations.indices.filter { i ->
    when (val operation = operations[i]) {
      is RcWidthModifier -> operation.value.isMeasured()
      is RcHeightModifier -> operation.value.isMeasured()
      is RcWidthInModifier -> operation.minimum.isMeasured() || operation.maximum.isMeasured()
      is RcHeightInModifier -> operation.minimum.isMeasured() || operation.maximum.isMeasured()
      else -> false
    }
  }
}
