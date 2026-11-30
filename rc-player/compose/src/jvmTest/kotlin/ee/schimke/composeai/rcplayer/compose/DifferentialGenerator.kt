package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.HALF_ALPHA_RED_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_ACCENT_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_LEVEL
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_SAMPLES
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_SINCE
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_TINT_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.RATIO_MINUS_ZERO
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.STEPS_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_FRACTION_INTEGER_VIEW
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_LARGER_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_LEVEL_VALUE
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Clear
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Click
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Frame
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.HostWrite
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Reopen
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetBoolean
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetColor
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetFloat
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetFloatArray
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetInteger
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetLong
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetString
import java.util.Random

/**
 * The seeded sequences: random host writes and clears, clicks, reopens and frames from [Random],
 * whose algorithm Java specifies exactly so a seed gives the same sequence on every JDK. Of these
 * only those that reach something no earlier sequence reached are kept ([keepNewCoverage]).
 */
internal object DifferentialGenerator {
  /** A fixture size budget, not a saturation point: more candidates still add coverage. */
  const val CANDIDATE_SEQUENCES = 500
  const val FIRST_SEED = 1L

  /**
   * At least a write and a step after it; at most room for write, click, reopen, rewrite chains.
   */
  private const val MIN_STEPS = 4
  private const val MAX_STEPS = 16

  // A roll below each bound picks that step: 12% repeat the last host write (a new write when
  // there is none), 45% a host write, 5% a clear, 26% a click, 7% a reopen, and the rest a frame.
  private const val PERCENT = 100
  private const val REPEAT_BELOW = 12
  private const val HOST_WRITE_BELOW = 57
  private const val CLEAR_BELOW = 62
  private const val CLICK_BELOW = 88
  private const val REOPEN_BELOW = 95

  /**
   * One host write in this many uses any setter; the rest use the one the name's variable takes.
   */
  private const val ANY_SETTER_ODDS = 4

  /** One string write in this many is past the string limit: rare, so most string writes land. */
  private const val PAST_LIMIT_ODDS = 40

  /**
   * Ordinary values: floats are eighths (exact in binary). The ranges are small enough that an
   * ordinary value now and then equals an edge value or a click's write, so equal writes happen.
   */
  private const val EIGHTHS = 8
  private const val ORDINARY_FLOAT_RANGE = 500
  private const val ORDINARY_INTEGER_RANGE = 50

  /** An ordinary float array holds one to this many ordinary floats. */
  private const val MAX_ORDINARY_ARRAY_SIZE = 3

  /** 2^31, which `Int.MAX_VALUE` rounds up to as a float. */
  private val FIRST_FLOAT_PAST_INT_MAX = Int.MAX_VALUE.toFloat()

  private const val NEGATIVE_FRACTION = -1.5f

  /** Far past any integer, yet finite. */
  private const val HUGE_FLOAT = 1e30f

  /** Signed zeros, fractions, huge and tiny values, and the first float past `Int.MAX_VALUE`. */
  private val FINITE_EDGE_FLOATS =
    listOf(
      0f,
      RATIO_MINUS_ZERO,
      1f,
      INITIAL_LEVEL,
      USER_COUNT_FRACTION,
      USER_COUNT_LARGER_FRACTION,
      NEGATIVE_FRACTION,
      STEPS_INTEGER.toFloat(),
      HUGE_FLOAT,
      -HUGE_FLOAT,
      Float.MIN_VALUE,
      Float.MAX_VALUE,
      FIRST_FLOAT_PAST_INT_MAX,
    )

  /** Common values, the document's own and what clicks write, again so equal writes happen. */
  private val COMMON_FLOATS =
    listOf(
      0f,
      1f,
      USER_COUNT_FRACTION,
      USER_COUNT_LARGER_FRACTION,
      USER_LEVEL_VALUE,
      INITIAL_USER_COUNT.toFloat(),
      RATIO_MINUS_ZERO,
    )

  /** Entered once against many finite ones, because the native player refuses them. */
  private val NON_FINITE_FLOATS =
    listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)

  private val EDGE_FLOATS = FINITE_EDGE_FLOATS + COMMON_FLOATS + NON_FINITE_FLOATS

  /** Small values, what clicks write, and the extremes. */
  private val EDGE_INTEGERS =
    listOf(
      0,
      1,
      -1,
      USER_COUNT_FRACTION_INTEGER_VIEW,
      INITIAL_USER_COUNT,
      STEPS_INTEGER,
      USER_COUNT_INTEGER,
      COUNT_INTEGER,
      Int.MAX_VALUE,
      Int.MIN_VALUE,
    )

  /** Zero, the document's instant, the first long past `Int.MAX_VALUE`, and the extremes. */
  private val EDGE_LONGS =
    listOf(0L, -1L, INITIAL_SINCE, Int.MAX_VALUE + 1L, Long.MAX_VALUE, Long.MIN_VALUE)

  /**
   * Empty, the document's own, signed zeros, and a non-finite element the native player refuses.
   */
  private val EDGE_FLOAT_ARRAYS =
    listOf(
      emptyList(),
      INITIAL_SAMPLES,
      listOf(0f, -0f),
      listOf(Float.NaN),
      listOf(1f, Float.POSITIVE_INFINITY),
    )

  private const val TRANSPARENT_ARGB = 0
  private const val OPAQUE_WHITE_ARGB = -1

  private val EDGE_COLORS =
    listOf(
      TRANSPARENT_ARGB,
      OPAQUE_WHITE_ARGB,
      INITIAL_ACCENT_ARGB,
      HALF_ALPHA_RED_ARGB,
      INITIAL_TINT_ARGB,
    )

  // Sets for membership; `equals` keeps -0 apart from 0 and every NaN together.
  private val EDGE_FLOAT_SET = EDGE_FLOATS.toSet()
  private val EDGE_INTEGER_SET = EDGE_INTEGERS.toSet()
  private val EDGE_COLOR_SET = EDGE_COLORS.toSet()
  private val EDGE_LONG_SET = EDGE_LONGS.toSet()
  private val EDGE_FLOAT_ARRAY_SET = EDGE_FLOAT_ARRAYS.toSet()

  private val CLICK_COMPONENTS = DifferentialDocument.CLICKS.keys.toList()

  /** Every candidate seed's ops, before [keepNewCoverage] picks among them. */
  fun candidates(): List<DifferentialOpSequence> =
    (FIRST_SEED until FIRST_SEED + CANDIDATE_SEQUENCES).map { seed ->
      DifferentialOpSequence(sequenceNumber = seed, ops = generate(Random(seed)))
    }

  /**
   * The candidates, in order, that reach a [DifferentialReach] no earlier kept one reached, so the
   * kept ones reach what all of them reach.
   */
  fun keepNewCoverage(
    candidates: List<DifferentialOpSequence>,
    variableIndexOf: (String) -> Int?,
  ): List<DifferentialOpSequence> {
    val reached = mutableSetOf<DifferentialReach>()
    val kept = mutableListOf<DifferentialOpSequence>()
    for (candidate in candidates) {
      val reachesSomethingNew =
        reached.addAll(DifferentialReach.of(ops = candidate.ops, variableIndexOf = variableIndexOf))
      if (reachesSomethingNew) kept += candidate
    }
    return kept
  }

  /**
   * A host write's value when it is one of the edge values (every string and boolean is), else
   * null: an ordinary value stands for any other.
   */
  fun edgeValueOf(op: DifferentialOp): Any? =
    when (op) {
      is SetFloat -> op.hostValue.takeIf { it in EDGE_FLOAT_SET }
      is SetInteger -> op.hostValue.takeIf { it in EDGE_INTEGER_SET }
      is SetColor -> op.hostValue.takeIf { it in EDGE_COLOR_SET }
      is SetLong -> op.hostValue.takeIf { it in EDGE_LONG_SET }
      is SetFloatArray -> op.hostValue.takeIf { it in EDGE_FLOAT_ARRAY_SET }
      is SetBoolean,
      is SetString -> op.hostValue
      is Clear,
      is Click,
      Reopen,
      Frame -> null
    }

  private fun generate(random: Random): List<DifferentialOp> = buildList {
    var lastWrite: HostWrite? = null
    repeat(random.nextIntFrom(from = MIN_STEPS, until = MAX_STEPS + 1)) {
      val roll = random.nextInt(PERCENT)
      val op =
        when {
          roll < REPEAT_BELOW && lastWrite != null -> lastWrite
          roll < HOST_WRITE_BELOW -> hostWrite(random)
          roll < CLEAR_BELOW -> Clear(DifferentialHostNames.NAMES.pick(random))
          roll < CLICK_BELOW -> Click(CLICK_COMPONENTS.pick(random))
          roll < REOPEN_BELOW -> Reopen
          else -> Frame
        }
      if (op is HostWrite) lastWrite = op
      add(op)
    }
  }

  private fun hostWrite(random: Random): HostWrite {
    val (name, ownWrites) = DifferentialHostNames.WRITES_BY_NAME.pick(random)
    val kind =
      if (random.nextInt(ANY_SETTER_ODDS) != 0) ownWrites.pick(random)
      else DifferentialHostNames.ALL_WRITES.pick(random)
    return when (kind) {
      DifferentialStepKind.SET_FLOAT ->
        SetFloat(name = name, hostValue = random.edgeOr(EDGE_FLOATS) { ordinaryFloat() })
      DifferentialStepKind.SET_INTEGER ->
        SetInteger(name = name, hostValue = random.edgeOr(EDGE_INTEGERS) { ordinaryInteger() })
      DifferentialStepKind.SET_BOOLEAN -> SetBoolean(name = name, hostValue = random.nextBoolean())
      DifferentialStepKind.SET_STRING -> SetString(name = name, hostValue = randomString(random))
      DifferentialStepKind.SET_COLOR ->
        SetColor(name = name, hostValue = random.edgeOr(EDGE_COLORS) { nextInt() })
      DifferentialStepKind.SET_LONG ->
        SetLong(name = name, hostValue = random.edgeOr(EDGE_LONGS) { ordinaryLong() })
      DifferentialStepKind.SET_FLOAT_ARRAY ->
        SetFloatArray(
          name = name,
          hostValue = random.edgeOr(EDGE_FLOAT_ARRAYS) { ordinaryFloatArray() },
        )
      DifferentialStepKind.CLEAR,
      DifferentialStepKind.CLICK,
      DifferentialStepKind.REOPEN,
      DifferentialStepKind.FRAME -> error("$kind is not a host write")
    }
  }

  private fun Random.ordinaryFloat(): Float =
    nextIntFrom(from = -ORDINARY_FLOAT_RANGE * EIGHTHS, until = ORDINARY_FLOAT_RANGE * EIGHTHS) /
      EIGHTHS.toFloat()

  private fun Random.ordinaryInteger(): Int =
    nextIntFrom(from = -ORDINARY_INTEGER_RANGE, until = ORDINARY_INTEGER_RANGE)

  private fun Random.ordinaryLong(): Long = ordinaryInteger().toLong()

  private fun Random.ordinaryFloatArray(): List<Float> =
    List(nextIntFrom(from = 1, until = MAX_ORDINARY_ARRAY_SIZE + 1)) { ordinaryFloat() }

  /** A string within the limit, or one time in [PAST_LIMIT_ODDS] the one past it. */
  private fun randomString(random: Random): String =
    if (random.nextInt(PAST_LIMIT_ODDS) == 0) DifferentialStrings.PAST_LIMIT
    else DifferentialStrings.SEEDED_WITHIN_LIMIT.pick(random)

  /** An edge value half the time, otherwise an ordinary one. */
  private fun <T> Random.edgeOr(edges: List<T>, ordinary: Random.() -> T): T =
    if (nextBoolean()) edges.pick(this) else ordinary()

  private fun <T> List<T>.pick(random: Random): T = this[random.nextInt(size)]

  /** `Random.nextInt(origin, bound)` is not one of the algorithms Java specifies; this is. */
  private fun Random.nextIntFrom(from: Int, until: Int): Int = from + nextInt(until - from)
}

/**
 * What a step reaches, for [DifferentialGenerator.keepNewCoverage]: every (name, setter or clear)
 * pair and clicked component, and for each variable, which step follows which on it.
 */
internal sealed interface DifferentialReach {
  data class Write(val name: String, val kind: DifferentialStepKind) : DifferentialReach

  data class Clicked(val componentId: Int) : DifferentialReach

  /**
   * A step on the variable at [variableIndex] after [previousKind] on it, whether it repeats the
   * last host write to it, and its [edgeValue], so each edge value a candidate writes to a variable
   * after a kind of step is kept.
   */
  data class OnVariable(
    val variableIndex: Int,
    val previousKind: DifferentialStepKind?,
    val kind: DifferentialStepKind,
    val repeatsLastWrite: Boolean,
    val edgeValue: Any?,
  ) : DifferentialReach

  /**
   * A step that writes no variable (reopen, frame, undeclared name) after [previousKind] on one.
   */
  data class UntargetedStep(
    val variableIndex: Int,
    val previousKind: DifferentialStepKind,
    val kind: DifferentialStepKind,
  ) : DifferentialReach

  companion object {
    private val WRITES_BY_NAME = DifferentialHostNames.WRITES_BY_NAME.toMap()

    /** Whether the name's variable takes this kind of write, so the controllers store it. */
    private fun HostWrite.fitsItsVariable(): Boolean = kind in WRITES_BY_NAME.getValue(name)

    /** Linear in the steps, times the variables a step that writes none passes. */
    fun of(ops: List<DifferentialOp>, variableIndexOf: (String) -> Int?): Set<DifferentialReach> {
      val reached = mutableSetOf<DifferentialReach>()
      val lastKindByVariable = mutableMapOf<Int, DifferentialStepKind>()
      // A variable's first step after a reopen or frame counts as one after it, too.
      var lastUntargetedKind: DifferentialStepKind? = null
      val lastWriteByVariable = mutableMapOf<Int, HostWrite>()
      for (op in ops) {
        when (op) {
          is HostWrite -> reached += Write(name = op.name, kind = op.kind)
          is Clear -> reached += Write(name = op.name, kind = op.kind)
          is Click -> reached += Clicked(op.componentId)
          Reopen,
          Frame -> Unit
        }
        val variableIndex =
          when (op) {
            is HostWrite -> variableIndexOf(op.name)
            is Clear -> variableIndexOf(op.name)
            is Click -> DifferentialDocument.variableIndexWrittenBy(op.componentId)
            Reopen,
            Frame -> null
          }
        val passesEveryVariable = op == Reopen || op == Frame
        if (variableIndex == null) {
          lastKindByVariable.forEach { (variable, previous) ->
            reached +=
              UntargetedStep(variableIndex = variable, previousKind = previous, kind = op.kind)
          }
        }
        // So the next step on each variable is reached as one after this reopen or frame.
        if (passesEveryVariable) {
          lastKindByVariable.replaceAll { _, _ -> op.kind }
          lastUntargetedKind = op.kind
        }
        if (variableIndex != null) {
          val lastWrite = lastWriteByVariable[variableIndex]
          val repeats =
            op is HostWrite && lastWrite?.kind == op.kind && lastWrite.hostValue == op.hostValue
          val edgeValue = DifferentialGenerator.edgeValueOf(op)
          reached +=
            OnVariable(
              variableIndex = variableIndex,
              previousKind = lastKindByVariable[variableIndex] ?: lastUntargetedKind,
              kind = op.kind,
              repeatsLastWrite = repeats,
              edgeValue = edgeValue,
            )
          lastKindByVariable[variableIndex] = op.kind
          if (op is HostWrite && op.fitsItsVariable()) lastWriteByVariable[variableIndex] = op
        }
      }
      return reached
    }
  }
}
