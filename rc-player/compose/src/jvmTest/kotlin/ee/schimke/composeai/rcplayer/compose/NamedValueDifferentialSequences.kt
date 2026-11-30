package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.COUNT_PLUS_ONE_ON_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.FLOAT_0_25_ON_USER_LEVEL
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.FLOAT_2_5_ON_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.FLOAT_7_5_ON_STEPS
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.FLOAT_9_75_ON_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INT_0_ON_USER_FLAG
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INT_42_ON_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INT_4_ON_RATIO
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INT_7_ON_STEPS
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.INT_9_ON_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.TEXT_EMPTY_ON_LABEL
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.TEXT_FROM_DOCUMENT_ON_USER_TITLE
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Click
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Frame
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Reopen
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetBoolean
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetColor
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetFloat
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetInteger
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetString
import ee.schimke.composeai.rcplayer.compose.DifferentialStrings.EMOJI
import ee.schimke.composeai.rcplayer.compose.DifferentialStrings.PAST_LIMIT
import ee.schimke.composeai.rcplayer.compose.DifferentialStrings.READY

/**
 * A kind of step and the letter the fixture spells it with; the Swift suite's
 * `DifferentialStepKind` reads the same letters.
 */
internal enum class DifferentialStepKind(val letter: String, val isHostWrite: Boolean) {
  SET_FLOAT("F", isHostWrite = true),
  SET_INTEGER("I", isHostWrite = true),
  SET_BOOLEAN("B", isHostWrite = true),
  SET_STRING("S", isHostWrite = true),
  SET_COLOR("C", isHostWrite = true),
  CLICK("K", isHostWrite = false),
  REOPEN("R", isHostWrite = false),
  FRAME("P", isHostWrite = false),
}

/** One step of a sequence: a host write to [HostWrite.name], a click, a reopen or a frame. */
internal sealed class DifferentialOp(val kind: DifferentialStepKind) {
  sealed class HostWrite(val name: String, kind: DifferentialStepKind) : DifferentialOp(kind) {
    /** The written value, compared with `equals`: by bits for a float, so -0 is not 0. */
    abstract val hostValue: Any
  }

  class SetFloat(name: String, override val hostValue: Float) :
    HostWrite(name, DifferentialStepKind.SET_FLOAT)

  class SetInteger(name: String, override val hostValue: Int) :
    HostWrite(name, DifferentialStepKind.SET_INTEGER)

  class SetBoolean(name: String, override val hostValue: Boolean) :
    HostWrite(name, DifferentialStepKind.SET_BOOLEAN)

  /** One of [DifferentialStrings.ALL], which the fixture records by index. */
  class SetString(name: String, override val hostValue: String) :
    HostWrite(name, DifferentialStepKind.SET_STRING)

  class SetColor(name: String, override val hostValue: Int) :
    HostWrite(name, DifferentialStepKind.SET_COLOR)

  class Click(val component: Int) : DifferentialOp(DifferentialStepKind.CLICK)

  data object Reopen : DifferentialOp(DifferentialStepKind.REOPEN)

  data object Frame : DifferentialOp(DifferentialStepKind.FRAME)
}

/** A sequence's ops, and the seed it is reported by: negative for a directed case. */
internal class DifferentialSeedOps(val seed: Long, val ops: List<DifferentialOp>)

/**
 * Cases the seeded sequences reach only by chance: a float and an integer written to one id, an
 * equal host write after a click, a reopen, and a write the native player refuses.
 */
internal val DIRECTED_SEQUENCES: List<DifferentialSeedOps> =
  listOf(
      // A float onto an integer, then a host integer: the stale float view (#974).
      listOf(Click(FLOAT_2_5_ON_USER_COUNT), SetInteger("count", 7)),
      // The same with the integer the float left behind, which AndroidX skips as no change.
      listOf(Click(FLOAT_2_5_ON_USER_COUNT), SetInteger("count", 2)),
      listOf(
        Click(FLOAT_9_75_ON_USER_COUNT),
        Click(INT_9_ON_USER_COUNT),
        Click(FLOAT_2_5_ON_USER_COUNT),
        Click(COUNT_PLUS_ONE_ON_USER_COUNT),
      ),
      listOf(
        Click(FLOAT_7_5_ON_STEPS),
        SetBoolean("steps", true),
        Click(FLOAT_7_5_ON_STEPS),
        Click(INT_7_ON_STEPS),
      ),
      // The float view a float write left on an integer, carried across a reopen.
      listOf(Click(FLOAT_2_5_ON_USER_COUNT), Reopen, SetInteger("count", 7), Reopen),
      // An equal host write after a click: no change, the click's value stands.
      listOf(SetInteger("count", 5), Click(INT_9_ON_USER_COUNT), SetInteger("count", 5)),
      listOf(
        SetString("title", READY),
        Click(TEXT_FROM_DOCUMENT_ON_USER_TITLE),
        SetString("USER:title", READY),
      ),
      // -0.0 after 0.0 is a change: the controllers compare floats by their bits.
      listOf(SetFloat("level", 0f), Click(FLOAT_0_25_ON_USER_LEVEL), SetFloat("level", -0f)),
      // A boolean and the integer it stands for are different host values.
      listOf(SetBoolean("flag", true), Click(INT_0_ON_USER_FLAG), SetInteger("flag", 1)),
      listOf(Click(INT_4_ON_RATIO), Reopen),
      listOf(
        SetColor("accent", 0x80FF0000.toInt()),
        Click(INT_42_ON_COUNT),
        Click(TEXT_EMPTY_ON_LABEL),
        Reopen,
        Frame,
        SetString("label", EMOJI),
        Reopen,
      ),
      // Refused natively and stored by Kotlin, a click, then the native last value again.
      listOf(
        SetFloat("level", 1f),
        SetFloat("level", Float.NaN),
        Click(FLOAT_0_25_ON_USER_LEVEL),
        SetFloat("level", 1f),
      ),
      listOf(
        SetString("title", READY),
        SetString("title", PAST_LIMIT),
        Click(TEXT_FROM_DOCUMENT_ON_USER_TITLE),
        SetString("title", READY),
      ),
    )
    .mapIndexed { index, ops -> DifferentialSeedOps(seed = -(index + 1L), ops) }

/** The names a host writes: declared ones in both spellings, and names no variable answers to. */
internal object DifferentialHostNames {
  private val INTEGER_WRITES =
    listOf(DifferentialStepKind.SET_INTEGER, DifferentialStepKind.SET_BOOLEAN)
  private val FLOAT_WRITES = listOf(DifferentialStepKind.SET_FLOAT)
  private val STRING_WRITES = listOf(DifferentialStepKind.SET_STRING)
  private val COLOR_WRITES = listOf(DifferentialStepKind.SET_COLOR)

  /** Every host write, in the order the generator draws them. */
  val ALL_WRITES = DifferentialStepKind.entries.filter { it.isHostWrite }

  /** Each name with the writes its variable takes; `USER:steps` and `USER:tint` reach none. */
  val WRITES_BY_NAME: List<Pair<String, List<DifferentialStepKind>>> =
    listOf(
      "count" to INTEGER_WRITES,
      "USER:count" to INTEGER_WRITES,
      "flag" to INTEGER_WRITES,
      "USER:flag" to INTEGER_WRITES,
      "steps" to INTEGER_WRITES,
      "USER:steps" to INTEGER_WRITES,
      "level" to FLOAT_WRITES,
      "USER:level" to FLOAT_WRITES,
      "ratio" to FLOAT_WRITES,
      "title" to STRING_WRITES,
      "USER:title" to STRING_WRITES,
      "label" to STRING_WRITES,
      "accent" to COLOR_WRITES,
      "tint" to COLOR_WRITES,
      "USER:tint" to COLOR_WRITES,
      "missing" to ALL_WRITES,
      "USER:missing" to ALL_WRITES,
    )
}
