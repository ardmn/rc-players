package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.HALF_ALPHA_RED_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_ACCENT_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INITIAL_TINT_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.STEPS_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_FRACTION_INTEGER_VIEW
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_LARGER_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_LEVEL_VALUE
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Click
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Frame
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.HostWrite
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Reopen
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetBoolean
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetColor
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetFloat
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetInteger
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetString

/**
 * The seeded sequences: random host writes, clicks, reopens and frames from [SplitMix64], of which
 * only those that reach something no earlier sequence reached are kept ([keepNewCoverage]).
 */
internal object DifferentialGenerator {
  const val CANDIDATE_SEQUENCES = 500
  const val FIRST_SEED = 1L

  /** Sequence lengths, inclusive. */
  private const val MIN_STEPS = 4
  private const val MAX_STEPS = 16

  // A roll below each bound picks that step: 12% repeat the last host write (a new write when
  // there is none), 50% a host write, 26% a click, 7% a reopen, and the rest a frame.
  private const val PERCENT = 100
  private const val REPEAT_BELOW = 12
  private const val HOST_WRITE_BELOW = 62
  private const val CLICK_BELOW = 88
  private const val REOPEN_BELOW = 95

  /**
   * One host write in this many uses any setter; the rest use the one the name's variable takes.
   */
  private const val ANY_SETTER_ODDS = 4

  /** One string write in this many is past the string limit, as rare as a non-finite float. */
  private const val PAST_LIMIT_ODDS = 40

  /** Ordinary floats are eighths, exact in binary, in `±ORDINARY_FLOAT_RANGE`. */
  private const val EIGHTHS = 8
  private const val ORDINARY_FLOAT_RANGE = 500
  private const val ORDINARY_INTEGER_RANGE = 50

  /** 2^31, which `Int.MAX_VALUE` rounds up to as a float. */
  private val FIRST_FLOAT_PAST_INT_MAX = Int.MAX_VALUE.toFloat()

  /** Signed zeros, fractions, huge and tiny values, and the first float past `Int.MAX_VALUE`. */
  private val FINITE_EDGE_FLOATS =
    listOf(
      0f,
      -0f,
      1f,
      0.5f,
      USER_COUNT_FRACTION,
      USER_COUNT_LARGER_FRACTION,
      -1.5f,
      7f,
      1e30f,
      -1e30f,
      Float.MIN_VALUE,
      Float.MAX_VALUE,
      FIRST_FLOAT_PAST_INT_MAX,
    )

  /** Common values and what clicks write, entered again so equal writes happen. */
  private val CLICK_FLOATS =
    listOf(0f, 1f, USER_COUNT_FRACTION, USER_COUNT_LARGER_FRACTION, USER_LEVEL_VALUE, 3f, -0f)

  /** Entered once against many finite ones, because the native player refuses them. */
  private val NON_FINITE_FLOATS = listOf(Float.NaN, Float.POSITIVE_INFINITY)

  private val EDGE_FLOATS = FINITE_EDGE_FLOATS + CLICK_FLOATS + NON_FINITE_FLOATS
  /** Small values, what clicks write, and the extremes. */
  private val EDGE_INTEGERS =
    listOf(
      0,
      1,
      -1,
      USER_COUNT_FRACTION_INTEGER_VIEW,
      3,
      STEPS_INTEGER,
      USER_COUNT_INTEGER,
      COUNT_INTEGER,
      Int.MAX_VALUE,
      Int.MIN_VALUE,
    )

  /** Transparent, opaque white (all bits set), and the document's own colours. */
  private val EDGE_COLORS =
    listOf(0, -1, INITIAL_ACCENT_ARGB, HALF_ALPHA_RED_ARGB, INITIAL_TINT_ARGB)

  // Sets for membership; `equals` keeps -0 apart from 0 and every NaN together.
  private val EDGE_FLOAT_SET = EDGE_FLOATS.toSet()
  private val EDGE_INTEGER_SET = EDGE_INTEGERS.toSet()
  private val EDGE_COLOR_SET = EDGE_COLORS.toSet()

  private val CLICK_COMPONENTS = DifferentialDocument.CLICKS.keys.toList()

  /** Every candidate seed's ops, before [keepNewCoverage] picks among them. */
  fun candidates(): List<DifferentialOpSequence> =
    (FIRST_SEED until FIRST_SEED + CANDIDATE_SEQUENCES).map { seed ->
      DifferentialOpSequence(seed, generate(SplitMix64(seed)))
    }

  /**
   * The candidates, in order, that reach a [DifferentialReach] no earlier kept one reached: the
   * same reach as all of them, in about 70% of the steps.
   */
  fun keepNewCoverage(
    candidates: List<DifferentialOpSequence>,
    variableIndexOf: (String) -> Int?,
  ): List<DifferentialOpSequence> {
    val reached = mutableSetOf<DifferentialReach>()
    return candidates.filter { reached.addAll(DifferentialReach.of(it.ops, variableIndexOf)) }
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
      is SetBoolean,
      is SetString -> op.hostValue
      is Click,
      Reopen,
      Frame -> null
    }

  private fun generate(random: SplitMix64): List<DifferentialOp> = buildList {
    var lastWrite: HostWrite? = null
    repeat(random.nextInt(MIN_STEPS, MAX_STEPS + 1)) {
      val roll = random.nextInt(PERCENT)
      val op =
        when {
          roll < REPEAT_BELOW && lastWrite != null -> lastWrite
          roll < HOST_WRITE_BELOW -> hostWrite(random)
          roll < CLICK_BELOW -> Click(CLICK_COMPONENTS.random(random))
          roll < REOPEN_BELOW -> Reopen
          else -> Frame
        }
      if (op is HostWrite) lastWrite = op
      add(op)
    }
  }

  private fun hostWrite(random: SplitMix64): HostWrite {
    val (name, ownWrites) = DifferentialHostNames.WRITES_BY_NAME.random(random)
    val kind =
      if (random.nextInt(ANY_SETTER_ODDS) != 0) ownWrites.random(random)
      else DifferentialHostNames.ALL_WRITES.random(random)
    return when (kind) {
      DifferentialStepKind.SET_FLOAT ->
        SetFloat(name, random.edgeOr(EDGE_FLOATS) { ordinaryFloat() })
      DifferentialStepKind.SET_INTEGER ->
        SetInteger(name, random.edgeOr(EDGE_INTEGERS) { ordinaryInteger() })
      DifferentialStepKind.SET_BOOLEAN -> SetBoolean(name, random.nextBoolean())
      DifferentialStepKind.SET_STRING -> SetString(name, randomString(random))
      DifferentialStepKind.SET_COLOR -> SetColor(name, random.edgeOr(EDGE_COLORS) { nextInt() })
      DifferentialStepKind.CLICK,
      DifferentialStepKind.REOPEN,
      DifferentialStepKind.FRAME -> error("$kind is not a host write")
    }
  }

  private fun SplitMix64.ordinaryFloat(): Float =
    nextInt(-ORDINARY_FLOAT_RANGE * EIGHTHS, ORDINARY_FLOAT_RANGE * EIGHTHS) / EIGHTHS.toFloat()

  private fun SplitMix64.ordinaryInteger(): Int =
    nextInt(-ORDINARY_INTEGER_RANGE, ORDINARY_INTEGER_RANGE)

  /** Any string but the one past the limit, which comes one time in [PAST_LIMIT_ODDS]. */
  private fun randomString(random: SplitMix64): String {
    val strings = DifferentialStrings.ALL
    return if (random.nextInt(PAST_LIMIT_ODDS) == 0) strings.last()
    else strings[random.nextInt(strings.lastIndex)]
  }

  /** An edge value half the time, otherwise an ordinary one. */
  private fun <T> SplitMix64.edgeOr(edges: List<T>, ordinary: SplitMix64.() -> T): T =
    if (nextBoolean()) edges.random(this) else ordinary()

  private fun <T> List<T>.random(random: SplitMix64): T = this[random.nextInt(size)]
}

/**
 * What a step reaches, for [DifferentialGenerator.keepNewCoverage]: every (name, setter) pair and
 * clicked component, and for each variable, which step follows which on it.
 */
internal sealed interface DifferentialReach {
  data class Write(val name: String, val kind: DifferentialStepKind) : DifferentialReach

  data class Clicked(val component: Int) : DifferentialReach

  /**
   * A step on the variable at [variableIndex] after [previousKind] on it, whether it repeats the
   * last host write to it, and its [edgeValue], so every edge value reaches every variable after
   * every kind of step.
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
    /** Linear in the steps, times the variables a step that writes none passes. */
    fun of(ops: List<DifferentialOp>, variableIndexOf: (String) -> Int?): Set<DifferentialReach> {
      val reached = mutableSetOf<DifferentialReach>()
      val lastKindByVariable = mutableMapOf<Int, DifferentialStepKind>()
      val lastWriteByVariable = mutableMapOf<Int, HostWrite>()
      for (op in ops) {
        val variableIndex =
          when (op) {
            is HostWrite -> variableIndexOf(op.name).also { reached += Write(op.name, op.kind) }
            is Click ->
              DifferentialDocument.variableIndexWrittenBy(op.component).also {
                reached += Clicked(op.component)
              }
            Reopen,
            Frame -> null
          }
        if (variableIndex == null) {
          lastKindByVariable.forEach { (variable, previous) ->
            reached += UntargetedStep(variable, previous, op.kind)
          }
        } else {
          val lastWrite = lastWriteByVariable[variableIndex]
          val repeats =
            op is HostWrite && lastWrite?.kind == op.kind && lastWrite.hostValue == op.hostValue
          val edgeValue = DifferentialGenerator.edgeValueOf(op)
          reached +=
            OnVariable(
              variableIndex,
              lastKindByVariable[variableIndex],
              op.kind,
              repeats,
              edgeValue,
            )
          lastKindByVariable[variableIndex] = op.kind
          if (op is HostWrite) lastWriteByVariable[variableIndex] = op
        }
      }
      return reached
    }
  }
}

/**
 * SplitMix64 (Steele, Lea and Flood, "Fast splittable pseudorandom number generators", 2014), so
 * the seeded sequences depend on this file alone: `kotlin.random` and `java.util.random` do not fix
 * their bounded draws across versions.
 */
internal class SplitMix64(seed: Long) {
  private var state = seed

  private fun next(): Long {
    state += GOLDEN_GAMMA
    var mixed = state
    mixed = (mixed xor (mixed ushr SHIFT_1)) * MIX_MULTIPLIER_1
    mixed = (mixed xor (mixed ushr SHIFT_2)) * MIX_MULTIPLIER_2
    return mixed xor (mixed ushr SHIFT_3)
  }

  /** Uniform in `0 until bound`, by rejection. */
  fun nextInt(bound: Int): Int {
    require(bound > 0)

    val limit = Long.MAX_VALUE - Long.MAX_VALUE % bound
    while (true) {
      val candidate = next() ushr 1
      if (candidate < limit) return (candidate % bound).toInt()
    }
  }

  fun nextInt(from: Int, until: Int): Int = from + nextInt(until - from)

  fun nextInt(): Int = (next() ushr Int.SIZE_BITS).toInt()

  fun nextBoolean(): Boolean = next() < 0

  private companion object {
    // The paper's constants.
    val GOLDEN_GAMMA = 0x9e3779b97f4a7c15uL.toLong()
    val MIX_MULTIPLIER_1 = 0xbf58476d1ce4e5b9uL.toLong()
    val MIX_MULTIPLIER_2 = 0x94d049bb133111ebuL.toLong()
    const val SHIFT_1 = 30
    const val SHIFT_2 = 27
    const val SHIFT_3 = 31
  }
}
