@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.Limits
import androidx.compose.remote.core.RemoteComposeState
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.VariableSupport
import androidx.compose.remote.core.operations.DataDynamicListFloat
import androidx.compose.remote.core.operations.FloatExpression
import androidx.compose.remote.core.operations.ShaderData
import androidx.compose.remote.core.operations.TextFromFloat
import androidx.compose.remote.core.operations.TextLength
import androidx.compose.remote.core.operations.TextMerge
import androidx.compose.remote.core.operations.UpdateDynamicFloatList
import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import androidx.compose.remote.core.operations.utilities.ArrayAccess
import androidx.compose.remote.core.operations.utilities.DataMap
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import java.io.File
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Test

/**
 * Host values AndroidX's `setNamed*Override` accept, run through AndroidX remote-core, with the
 * player held to its answers; where AndroidX throws, each test pins what the players do instead.
 *
 * The tables are also the Swift player's fixture; `-Prc.hostValueParity.update=true` rewrites it.
 */
class AndroidxHostValueParityTest {

  @Test
  fun aHostFloatIsStoredWithJavasIntegerView() {
    for (hostFloat in EDGE_FLOATS) {
      val androidxState = RemoteComposeState()
      val player = RcPlayerState(floatDocument())

      androidxState.overrideFloat(ID, hostFloat)
      player.setNamedValue(HOST_FLOAT, RcNamedValue.FloatValue(hostFloat))

      assertSameFloat(
        androidxState.getFloat(ID),
        requireNotNull(player.float(ID)),
        "float $hostFloat",
      )
      assertEquals(androidxState.getInteger(ID), player.integer(ID), "integer view of $hostFloat")
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test
  fun aHostFloatOutsideTheStateDataIdsIsDropped() {
    for (variableId in OUTSIDE_STATE_DATA) {
      val androidxState = RemoteComposeState()
      val player = RcPlayerState(namedOnlyDocument(variableId, RcNamedVariable.FLOAT_TYPE))

      androidxState.overrideFloat(variableId, 1f)
      androidxState.updateFloat(variableId, 1f)
      player.setNamedValue(BOUNDS_NAME, RcNamedValue.FloatValue(1f))

      assertEquals(0f, androidxState.getFloat(variableId), "AndroidX, id $variableId")
      assertEquals(0f, player.float(variableId) ?: 0f, "player, id $variableId")
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test
  fun aHostIntegerOutsideTheStateDataIdsIsDropped() {
    for (variableId in OUTSIDE_STATE_DATA) {
      val androidxState = RemoteComposeState()
      val player = RcPlayerState(namedOnlyDocument(variableId, RcNamedVariable.INT_TYPE))

      androidxState.overrideInteger(variableId, 1)
      androidxState.updateInteger(variableId, 1)
      player.setNamedValue(BOUNDS_NAME, RcNamedValue.Integer(1))

      assertEquals(0, androidxState.getInteger(variableId), "AndroidX, id $variableId")
      assertEquals(0, player.integer(variableId) ?: 0, "player, id $variableId")
      assertEquals(0f, player.float(variableId) ?: 0f, "player's float view, id $variableId")
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test
  fun aHostTextOutsideTheStateDataIdsIsDropped() {
    for (variableId in OUTSIDE_STATE_DATA) {
      val androidxState = RemoteComposeState()
      val player = RcPlayerState(namedOnlyDocument(variableId, RcNamedVariable.STRING_TYPE))

      androidxState.overrideData(variableId, BOUNDS_TEXT)
      androidxState.updateData(variableId, BOUNDS_TEXT)
      player.setNamedValue(BOUNDS_NAME, RcNamedValue.Text(BOUNDS_TEXT))

      assertNull(androidxState.getFromId(variableId), "AndroidX, id $variableId")
      assertNull(player.text(variableId), "player, id $variableId")
    }
  }

  /**
   * AndroidX's `!=` notifies a variable's listeners on every NaN write (NaN is never equal to
   * itself) and on no write of -0.0 over 0.0. Stored values are unaffected either way.
   */
  @Test
  fun androidxNotifiesOnEveryNaNWriteAndOnNoSignedZeroWrite() {
    val state = RemoteComposeState()
    state.setContext(StateContext(state))
    var notified = 0
    state.listenToVar(ID, CountingListener { notified += 1 })

    state.overrideFloat(ID, Float.NaN)
    state.overrideFloat(ID, Float.NaN)

    assertEquals(2, notified, "one notification per NaN write")

    state.overrideFloat(ID, 0f)
    notified = 0
    state.overrideFloat(ID, -0f)

    assertEquals(0, notified)
    assertEquals(0f.toRawBits(), state.getFloat(ID).toRawBits())
  }

  /** The AndroidX defect the players do not copy: a NaN operand read from a variable. */
  @Test
  fun androidxTakesAVariablesNaNForAnOperator() {
    val state = RemoteComposeState().apply { overrideFloat(ID, Float.NaN) }
    val context = StateContext(state)
    val androidxExpression =
      FloatExpression(OUT, floatArrayOf(Utils.asNan(ID), 1f, AnimatedFloatExpression.ADD), null)
    androidxExpression.registerListening(context)
    androidxExpression.updateVariables(context)
    val playerWords = listOf(reference(ID), RcFloatWord.literal(1f), operator(ADD))

    assertFailsWith<RuntimeException> { androidxExpression.apply(context) }
    assertTrue(RcFloatExpressionEvaluator().evaluate(playerWords) { Float.NaN }.isNaN())
  }

  /** The NaN operand AndroidX's stack holds is the host's NaN, sign included, on every CPU. */
  @Test
  fun androidxStackHoldsTheHostsNaN() {
    val stackNaN = evaluateOnStack(produce(Float.NaN))

    assertEquals(Float.NaN.toRawBits(), stackNaN.toRawBits())
  }

  /**
   * Every operator over every triple of edge operands: AndroidX computes each on its stack (`0 0 /`
   * for NaN), the player reads each from a variable, as a host value reaches it. Where AndroidX
   * throws, the player reads 0.
   */
  @Test
  fun everyOperatorTreatsNonFiniteOperandsAsAndroidXDoes() {
    var compared = 0

    for ((operator, androidxResults) in operatorTable()) {
      for ((index, operands) in OPERAND_TRIPLES.withIndex()) {
        val androidxResult = androidxResults[index] ?: continue
        val playerResult = evaluateInPlayer(operator, operands)
        assertSameFloat(
          androidxResult,
          playerResult,
          "operator $operator over ${operands.toList()}",
        )
        compared += 1
      }
    }

    assertTrue(compared >= MIN_COMPARED_RESULTS, "compared $compared")
  }

  @Test
  fun textFromFloatFormatsNonFiniteValuesAsAndroidXDoes() {
    for (row in textFromFloatTable()) {
      val player = RcPlayerState(floatDocument())
      player.setNamedValue(HOST_FLOAT, RcNamedValue.FloatValue(row.hostFloat))

      player.applyTextOperation(
        RcTextFromFloat(OUT, reference(ID), row.before, row.after, row.flags),
      )

      val label = "format ${row.hostFloat} ${row.before}.${row.after} ${row.flags}"
      assertEquals(row.text, player.text(OUT), label)
    }
  }

  /** `TextLength` counts UTF-16 units (Java's `String.length`), however long the host's string. */
  @Test
  fun textLengthOfALongHostStringIsItsUtf16Length() {
    for (text in LONG_TEXTS) {
      val androidxState = RemoteComposeState()
      StateContext(androidxState).loadText(ID, text)
      val player = RcPlayerState(textDocument())
      player.setNamedValue(HOST_TEXT, RcNamedValue.Text(text))

      TextLength(OUT, ID).apply(StateContext(androidxState))
      player.applyTextOperation(RcTextLength(OUT, ID))

      assertEquals(androidxState.getFloat(OUT), player.float(OUT), "length of ${text.length}")
    }
  }

  /**
   * A merge within `TextMerge.MAX_TEXT_LENGTH` (TextMerge.java:41) concatenates on both; a longer
   * one throws in AndroidX and leaves the merged text as it was in the player.
   */
  @Test
  fun aMergeOverAndroidXsLimitThrowsThereAndChangesNothingHere() {
    for (text in LONG_TEXTS) {
      val context = StateContext(RemoteComposeState())
      context.loadText(ID, text)
      context.loadText(SUFFIX_ID, SUFFIX)
      val androidxMerge = TextMerge(OUT, ID, SUFFIX_ID)
      val player = RcPlayerState(textDocument())
      player.setNamedValue(HOST_TEXT, RcNamedValue.Text(text))

      player.applyTextOperation(RcTextMerge(OUT, ID, SUFFIX_ID))

      if (text.length + SUFFIX.length <= ANDROIDX_MAX_MERGE_LENGTH) {
        androidxMerge.apply(context)
        assertEquals(context.getText(OUT), player.text(OUT))
      } else {
        assertFailsWith<RuntimeException> { androidxMerge.apply(context) }
        assertEquals(TEXT_BEFORE_MERGE, player.text(OUT))
      }
    }
  }

  /**
   * A NaN length is an empty list (`(int) NaN`); one outside 0..2000 throws in AndroidX
   * (DataDynamicListFloat.java:74) and leaves the player with no list at that id.
   */
  @Test
  fun aDynamicListSizedByANonFiniteHostFloat() {
    for (length in EDGE_FLOATS) {
      val androidxState = RemoteComposeState().apply { overrideFloat(ID, length) }
      val player = RcPlayerState(floatDocument())
      player.setNamedValue(HOST_FLOAT, RcNamedValue.FloatValue(length))

      val androidxSize = runCatching { androidxDynamicList(androidxState, Utils.asNan(ID)).size }
      player.applyDataOperation(RcDynamicFloatList(LIST, reference(ID)))

      assertEquals(androidxSize.getOrNull(), player.floatValues(LIST)?.size, "length $length")
    }
  }

  /** A list element may be any float: AndroidX's `UpdateDynamicFloatList` writes it as given. */
  @Test
  fun aDynamicListElementTakesANonFiniteHostFloat() {
    for (hostFloat in EDGE_FLOATS) {
      val androidxState = RemoteComposeState().apply { overrideFloat(ID, hostFloat) }
      val player = RcPlayerState(floatDocument())
      player.setNamedValue(HOST_FLOAT, RcNamedValue.FloatValue(hostFloat))

      val androidxList =
        androidxDynamicList(androidxState, LIST_SIZE) { context ->
          UpdateDynamicFloatList(LIST, WRITTEN_INDEX, Utils.asNan(ID)).apply {
            updateVariables(context)
            apply(context)
          }
        }
      player.applyDataOperation(RcDynamicFloatList(LIST, RcFloatWord.literal(LIST_SIZE)))
      player.applyDataOperation(
        RcUpdateDynamicFloatList(LIST, RcFloatWord.literal(WRITTEN_INDEX), reference(ID)),
      )

      assertContentEquals(
        androidxList.map(Float::toRawBits),
        requireNotNull(player.floatValues(LIST)).map(Float::toRawBits),
        "element $hostFloat",
      )
    }
  }

  /** A host float array may hold any float, up to the 2000 every float list is capped at. */
  @Test
  fun aHostFloatArrayHoldsNonFiniteValuesUpToTheListCap() {
    val player = RcPlayerState(floatArrayDocument())
    val edgeValues = EDGE_FLOATS.toList()
    val tooManyValues = List(RcFloatList.MAX_VALUES + 1) { 1f }

    player.setNamedValue(HOST_SERIES, RcNamedValue.FloatArrayValue(edgeValues))
    val afterEdgeValues = requireNotNull(player.floatValues(LIST)).map(Float::toRawBits)
    player.setNamedValue(HOST_SERIES, RcNamedValue.FloatArrayValue(tooManyValues))
    val afterTooMany = requireNotNull(player.floatValues(LIST)).map(Float::toRawBits)

    assertContentEquals(edgeValues.map(Float::toRawBits), afterEdgeValues)
    assertContentEquals(afterEdgeValues, afterTooMany, "an array past the cap is ignored")
  }

  @Test
  fun theSwiftFixtureMatchesWhatAndroidXComputes() {
    val path = File(requireNotNull(System.getProperty(FIXTURE_PROPERTY)) { FIXTURE_PROPERTY })
    val expected = fixture()

    if (System.getProperty(UPDATE_PROPERTY) == "true") path.writeText(expected)

    assertEquals(expected, path.readText(), "regenerate with -P$UPDATE_PROPERTY=true")
  }

  // --- AndroidX tables ---

  /** Each operator's AndroidX result for each of [OPERAND_TRIPLES]; null where AndroidX threw. */
  private fun operatorTable(): List<Pair<Int, List<Float?>>> =
    (RcFloatExpressionEvaluator.OFFSET + 1..RcFloatExpressionEvaluator.LAST_OP).mapNotNull { id ->
      val results = androidxResults(id)
      // Random operators are not a function of their operands; nothing to compare.
      val deterministic =
        results.zip(androidxResults(id)).all { (first, second) ->
          first.sameFloatAs(second)
        }
      if (deterministic) id to results else null
    }

  private fun androidxResults(operator: Int): List<Float?> = OPERAND_TRIPLES.map { operands ->
    val words = operands.flatMap(::produce) + Float.fromBits(operator or NAN_SIGN)
    runCatching { evaluateOnStack(words) }.getOrNull()
  }

  /** [operator] over [operands], each read from a variable as a host value reaches it. */
  private fun evaluateInPlayer(operator: Int, operands: FloatArray): Float {
    val words = OPERAND_IDS.map(::reference) + operator(operator)
    return RcFloatExpressionEvaluator().evaluate(words) { word ->
      operands[OPERAND_IDS.indexOf(word.bits and ID_MASK)]
    }
  }

  private fun evaluateOnStack(words: List<Float>): Float =
    AnimatedFloatExpression().eval(RemoteComposeState(), words.toFloatArray(), words.size)

  /**
   * `0 0 /` leaves the CPU's default NaN, negative on x86 and positive on ARM, and `COPY_SIGN`
   * reads its sign; `CHANGE_SIGN` makes it the host's [Float.NaN] on both.
   */
  private val hostNaNWords: List<Float> by lazy {
    val divideZeroByZero = listOf(0f, 0f, AnimatedFloatExpression.DIV)
    val signBitSet = evaluateOnStack(divideZeroByZero).toRawBits() < 0
    if (signBitSet) divideZeroByZero + AnimatedFloatExpression.CHANGE_SIGN else divideZeroByZero
  }

  /** The words that leave [operand] on AndroidX's stack as a value, not an operator. */
  private fun produce(operand: Float): List<Float> =
    when {
      operand.isNaN() -> hostNaNWords
      operand == Float.POSITIVE_INFINITY -> listOf(1f, 0f, AnimatedFloatExpression.DIV)
      operand == Float.NEGATIVE_INFINITY -> listOf(-1f, 0f, AnimatedFloatExpression.DIV)
      else -> listOf(operand)
    }

  /** An AndroidX dynamic list at [LIST] sized by [length], after [then] ran on its context. */
  private fun androidxDynamicList(
    state: RemoteComposeState,
    length: Float,
    then: (RemoteContext) -> Unit = {},
  ): FloatArray {
    val context = StateContext(state)
    DataDynamicListFloat(LIST, length).apply {
      registerListening(context)
      updateVariables(context)
    }
    then(context)
    return requireNotNull(state.getDynamicFloats(LIST))
  }

  /** [hostFloat] is what the host wrote; [stored] what AndroidX's state then holds and formats. */
  private data class TextRow(
    val hostFloat: Float,
    val stored: Float,
    val before: Int,
    val after: Int,
    val flags: Int,
    val text: String,
  )

  private fun textFromFloatTable(): List<TextRow> = EDGE_FLOATS.flatMap { hostFloat ->
    TEXT_FORMATS.mapNotNull { (before, after, flags) ->
      val state = RemoteComposeState().apply { overrideFloat(ID, hostFloat) }
      val context = StateContext(state)
      runCatching {
        TextFromFloat(OUT, Utils.asNan(ID), before.toShort(), after.toShort(), flags).apply {
          registerListening(context)
          apply(context)
        }
        context.getText(OUT)
      }
        .getOrNull()
        ?.let { TextRow(hostFloat, state.getFloat(ID), before, after, flags, it) }
    }
  }

  private fun fixture(): String = buildString {
    appendLine("# Generated by AndroidxHostValueParityTest from AndroidX remote-core. Do not edit.")
    appendLine("format\t$FIXTURE_FORMAT")
    appendLine("mergeLimit\t${RcTextMerge.MAX_LENGTH}")
    appendLine("operands\t" + EDGE_OPERANDS.joinToString("\t") { hex(it) })
    // Each result is AndroidX's; where AndroidX throws, the player's, marked `k`.
    for ((operator, results) in operatorTable()) {
      append("operator\t").append(operator - RcFloatExpressionEvaluator.OFFSET)
      results.forEachIndexed { index, result ->
        append('\t')
        append(result?.let(::hex) ?: "k" + hex(evaluateInPlayer(operator, OPERAND_TRIPLES[index])))
      }
      appendLine()
    }
    for (row in textFromFloatTable()) {
      appendLine("text\t${hex(row.stored)}\t${row.before}\t${row.after}\t${row.flags}\t${row.text}")
    }
  }

  // --- Player documents ---

  private fun floatDocument() =
    document(
      RcFloatConstant(ID, RcFloatWord.literal(0f)),
      RcNamedVariable(ID, RcNamedVariable.FLOAT_TYPE, HOST_FLOAT),
    )

  private fun textDocument() =
    document(
      RcTextData(ID, ""),
      RcNamedVariable(ID, RcNamedVariable.STRING_TYPE, HOST_TEXT),
      RcTextData(SUFFIX_ID, SUFFIX),
      RcTextData(OUT, TEXT_BEFORE_MERGE),
    )

  private fun floatArrayDocument() =
    document(
      RcFloatList(LIST, listOf(RcFloatWord.literal(1f))),
      RcNamedVariable(LIST, RcNamedVariable.FLOAT_ARRAY_TYPE, HOST_SERIES),
    )

  /** A document declaring only the name [BOUNDS_NAME], of [type], at [id]: no value of its own. */
  private fun namedOnlyDocument(id: Int, type: Int) =
    document(RcNamedVariable(id = id, type = type, name = BOUNDS_NAME))

  private fun document(vararg operations: RcOperation) =
    RcDocument(RcHeader(RcVersion(0, 1, 0)), operations.toList())

  private fun assertSameFloat(expected: Float, actual: Float, message: String) {
    assertTrue(expected.sameFloatAs(actual), "$message: expected $expected, got $actual")
  }

  /** The same bits, or both NaN (whose payloads AndroidX does not preserve). */
  private fun Float?.sameFloatAs(other: Float?): Boolean =
    this?.toRawBits() == other?.toRawBits() || (this?.isNaN() == true && other?.isNaN() == true)

  /** A word reading float variable [id]: the id in a NaN's payload (`Utils.asNan`). */
  private fun reference(id: Int) = RcFloatWord(id or NAN_SIGN)

  /** An operator word: its id in a NaN's payload, as AndroidX encodes both. */
  private fun operator(id: Int) = RcFloatWord(id or NAN_SIGN)

  private fun interface CountingListener : VariableSupport {
    fun changed()

    override fun registerListening(context: RemoteContext) = Unit

    override fun updateVariables(context: RemoteContext) = Unit

    override fun markDirty() = changed()
  }

  companion object {
    // Document ids: any distinct ids above the system variables.
    private const val ID = 42
    private const val SUFFIX_ID = 43
    private const val OUT = 60
    private const val LIST = 70

    /** The host names of the variables at [ID] and [LIST], in the domain host names resolve to. */
    private val HOST_FLOAT = RcHostNames.userName("x")
    private val HOST_TEXT = RcHostNames.userName("s")
    private val HOST_SERIES = RcHostNames.userName("series")

    /** The ids `testBoundsChecking` writes: the first past `Limits.MAX_STATE_DATA`, and -1. */
    private val OUTSIDE_STATE_DATA = listOf(Limits.MAX_STATE_DATA, -1)

    /** The host name of the one variable a bounds test's document declares. */
    private val BOUNDS_NAME = RcHostNames.userName("bounds")

    /** The text `testBoundsChecking` writes. */
    private const val BOUNDS_TEXT = "test"

    /** A NaN's sign and exponent bits; the low bits carry a variable or operator id. */
    private const val NAN_SIGN = 0xff800000.toInt()
    private const val ID_MASK = 0xffff

    /** `AnimatedFloatExpression.ADD`'s operator id. */
    private const val ADD = RcFloatExpressionEvaluator.OFFSET + 1

    /** The variables an operator's three operands are read from. */
    private val OPERAND_IDS = listOf(1, 2, 3)

    private const val FIXTURE_FORMAT = "host-value-parity-v1"
    const val FIXTURE_PROPERTY: String = "rc.hostValueParity.fixture"
    const val UPDATE_PROPERTY: String = "rc.hostValueParity.update"

    private const val TEXT_BEFORE_MERGE = "before"
    private const val SUFFIX = "!"

    /** AndroidX `TextMerge.MAX_TEXT_LENGTH` (TextMerge.java:41). */
    private const val ANDROIDX_MAX_MERGE_LENGTH = 16 * 1024

    /** A dynamic list's size and the index written into it: any index inside the list. */
    private const val LIST_SIZE = 2f
    private const val WRITTEN_INDEX = 1f

    /**
     * NaN, the infinities and -0, beside finite values with a fraction of each sign, values past
     * `Int` (3e9) and the float extremes.
     */
    private val EDGE_FLOATS =
      floatArrayOf(
        Float.NaN,
        Float.POSITIVE_INFINITY,
        Float.NEGATIVE_INFINITY,
        -0f,
        1.75f,
        -2.75f,
        3e9f,
        -3e9f,
        Float.MAX_VALUE,
        Float.MIN_VALUE,
      )

    /** The non-finite values and both zeros, beside one finite value with a fraction. */
    private val EDGE_OPERANDS =
      floatArrayOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, 0f, -0f, 1.5f)

    private val OPERAND_TRIPLES: List<FloatArray> = EDGE_OPERANDS.flatMap { first ->
      EDGE_OPERANDS.flatMap { second ->
        EDGE_OPERANDS.map { third -> floatArrayOf(first, second, third) }
      }
    }

    /**
     * A floor on the operator results compared (measured: 15,084), so a table that silently emptied
     * fails.
     */
    private const val MIN_COMPARED_RESULTS = 10_000

    private const val NO_PADDING = TextFromFloat.PAD_AFTER_NONE or TextFromFloat.PAD_PRE_NONE

    private val TEXT_FLAGS =
      listOf(
        TextFromFloat.PAD_AFTER_SPACE,
        NO_PADDING,
        TextFromFloat.PAD_AFTER_ZERO or TextFromFloat.PAD_PRE_ZERO,
        TextFromFloat.GROUPING_BY3,
        TextFromFloat.OPTIONS_NEGATIVE_PARENTHESES,
        TextFromFloat.OPTIONS_ROUNDING,
        TextFromFloat.LEGACY_MODE,
        TextFromFloat.LEGACY_MODE or NO_PADDING,
        TextFromFloat.FULL_FORMAT,
      )

    /**
     * Digits before and after the point: 2.2 cuts 3e9's integer digits and 1.75's fraction pads,
     * 6.3 keeps every fraction digit of the edge values.
     */
    private val DIGIT_COUNTS = listOf(2 to 2, 6 to 3)

    private val TEXT_FORMATS: List<Triple<Int, Int, Int>> = TEXT_FLAGS.flatMap { flags ->
      DIGIT_COUNTS.map { (before, after) -> Triple(before, after, flags) }
    }

    /** Strings around each length limit, and far past them. */
    private val LONG_TEXTS: List<String> =
      listOf(
        // One past `Limits.MAX_STRING_SIZE` (Limits.java:42), a document string's limit.
        "x".repeat(4_001),
        "x".repeat(ANDROIDX_MAX_MERGE_LENGTH - SUFFIX.length),
        "x".repeat(ANDROIDX_MAX_MERGE_LENGTH),
        // A megabyte.
        "x".repeat(1_000_000),
        // Four bytes of UTF-8 and two UTF-16 units each: 20,000 units, past the merge limit.
        "😀".repeat(10_000),
      )

    /** A float's 32 bits as 8 hex digits, every NaN as the canonical one. */
    private fun hex(value: Float): String =
      (if (value.isNaN()) Float.NaN else value).toRawBits().toUInt().toString(16).padStart(8, '0')
  }
}

/** Just enough of a `RemoteContext` to run data operations against a `RemoteComposeState`. */
private class StateContext(state: RemoteComposeState) : RemoteContext() {
  init {
    mRemoteComposeState = state
  }

  private val state: RemoteComposeState
    get() = mRemoteComposeState

  override fun loadPathData(id: Int, winding: Int, data: FloatArray) = Unit

  override fun getPathData(id: Int): FloatArray? = null

  override fun loadVariableName(name: String, id: Int, type: Int) = Unit

  override fun loadColor(id: Int, color: Int) = state.updateColor(id, color)

  override fun setNamedColorOverride(name: String, color: Int) = Unit

  override fun setNamedStringOverride(name: String, value: String) = Unit

  override fun clearNamedStringOverride(name: String) = Unit

  override fun setNamedBooleanOverride(name: String, value: Boolean) = Unit

  override fun clearNamedBooleanOverride(name: String) = Unit

  override fun setNamedIntegerOverride(name: String, value: Int) = Unit

  override fun clearNamedIntegerOverride(name: String) = Unit

  override fun setNamedFloatOverride(name: String, value: Float) = Unit

  override fun clearNamedFloatOverride(name: String) = Unit

  override fun setNamedLong(name: String, value: Long) = Unit

  override fun setNamedDataOverride(name: String, value: Any) = Unit

  override fun clearNamedDataOverride(name: String) = Unit

  override fun addCollection(id: Int, collection: ArrayAccess) = state.addCollection(id, collection)

  override fun putDataMap(id: Int, map: DataMap) = state.putDataMap(id, map)

  override fun getDataMap(id: Int): DataMap? = state.getDataMap(id)

  override fun runAction(id: Int, metadata: String) = Unit

  override fun runNamedAction(id: Int, value: Any?) = Unit

  override fun putObject(id: Int, value: Any) = state.updateObject(id, value)

  override fun getObject(id: Int): Any? = state.getObject(id)

  override fun hapticEffect(type: Int) = Unit

  override fun loadBitmap(
    imageId: Int,
    encoding: Short,
    type: Short,
    width: Int,
    height: Int,
    bitmap: ByteArray,
  ) = Unit

  override fun loadText(id: Int, text: String) = state.updateData(id, text)

  override fun getText(id: Int): String? = state.getFromId(id) as String?

  override fun loadFloat(id: Int, value: Float) = state.updateFloat(id, value)

  override fun overrideFloat(id: Int, value: Float) = state.overrideFloat(id, value)

  override fun loadInteger(id: Int, value: Int) = state.updateInteger(id, value)

  override fun overrideInteger(id: Int, value: Int) = state.overrideInteger(id, value)

  override fun overrideText(id: Int, valueId: Int) = Unit

  override fun loadAnimatedFloat(id: Int, animatedFloat: FloatExpression) = Unit

  override fun loadShader(id: Int, value: ShaderData) = Unit

  override fun getFloat(id: Int): Float = state.getFloat(id)

  override fun getInteger(id: Int): Int = state.getInteger(id)

  override fun getLong(id: Int): Long = 0L

  override fun getColor(id: Int): Int = state.getColor(id)

  override fun listensTo(id: Int, variableSupport: VariableSupport) =
    state.listenToVar(id, variableSupport)

  override fun updateOps(): Int = 0

  override fun getShader(id: Int): ShaderData? = null

  override fun addClickArea(
    id: Int,
    contentDescription: Int,
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    metadataId: Int,
  ) = Unit
}
