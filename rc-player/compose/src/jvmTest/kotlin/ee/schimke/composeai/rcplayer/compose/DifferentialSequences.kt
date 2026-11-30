package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.ADD_ONE_TO_USER_COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.FLAG_ON
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.HALF_ALPHA_RED_ARGB
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_LABEL_EMPTY
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_RATIO_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_STEPS_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_STEPS_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_COUNT_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_COUNT_INTEGER
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_COUNT_LARGER_FRACTION
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_FLAG_OFF
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_LEVEL
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.SET_USER_TITLE_FROM_DOCUMENT
import ee.schimke.composeai.rcplayer.compose.DifferentialDocument.USER_COUNT_FRACTION_INTEGER_VIEW
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.ACCENT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.FLAG
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.LABEL
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.LEVEL
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.MISSING
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.RATIO
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.SAMPLES
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.SINCE
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.STEPS
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.TINT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.TITLE
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.user
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Clear
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Click
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Frame
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.Reopen
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetBoolean
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetColor
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetFloat
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetInteger
import ee.schimke.composeai.rcplayer.compose.DifferentialOp.SetString
import ee.schimke.composeai.rcplayer.compose.DifferentialStrings.COMPOSED_E_ACUTE
import ee.schimke.composeai.rcplayer.compose.DifferentialStrings.DECOMPOSED_E_ACUTE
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
  SET_LONG("L", isHostWrite = true),
  SET_FLOAT_ARRAY("A", isHostWrite = true),
  /** "X" for a host's clear: answered by the controller, but no write of a value. */
  CLEAR("X", isHostWrite = false),
  CLICK("K", isHostWrite = false),
  REOPEN("R", isHostWrite = false),
  /** "P" for a painted frame. */
  FRAME("P", isHostWrite = false),
}

/** One step of a sequence: a host write or clear, a click, a reopen or a frame. */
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

  class SetLong(name: String, override val hostValue: Long) :
    HostWrite(name, DifferentialStepKind.SET_LONG)

  /** A list, so `equals` compares the floats as [SetFloat] does. */
  class SetFloatArray(name: String, override val hostValue: List<Float>) :
    HostWrite(name, DifferentialStepKind.SET_FLOAT_ARRAY)

  /** The host clears [name]: its variable goes back to the document's value. */
  class Clear(val name: String) : DifferentialOp(DifferentialStepKind.CLEAR)

  class Click(val componentId: Int) : DifferentialOp(DifferentialStepKind.CLICK)

  data object Reopen : DifferentialOp(DifferentialStepKind.REOPEN)

  data object Frame : DifferentialOp(DifferentialStepKind.FRAME)
}

/** A sequence's ops and its number: the seed of a seeded one, negative for a directed case. */
internal class DifferentialOpSequence(val sequenceNumber: Long, val ops: List<DifferentialOp>)

/** Any integer but the view a fraction leaves on `count`. */
private const val COUNT_OTHER_THAN_FRACTION_VIEW = 7

/** A host value for `count` that no click writes. */
private const val HOST_COUNT = 5

/** Two floats the native player accepts, written before and after the NaN it refuses. */
private const val LEVEL_BEFORE_REFUSAL = 1f
private const val LEVEL_AFTER_REFUSAL = 3f

/**
 * Cases the seeded sequences reach only by chance; each comment states what the step order pins.
 */
internal val DIRECTED_SEQUENCES: List<DifferentialOpSequence> =
  listOf(
      // A fraction onto an integer, then a host integer: the stale float view
      // (yschimke/rc-players#974).
      listOf(Click(SET_USER_COUNT_FRACTION), SetInteger(COUNT, COUNT_OTHER_THAN_FRACTION_VIEW)),
      // The same with the integer view the fraction left, which AndroidX skips as no change.
      listOf(Click(SET_USER_COUNT_FRACTION), SetInteger(COUNT, USER_COUNT_FRACTION_INTEGER_VIEW)),
      // Fractions and the document's own integer writes alternating on one integer.
      listOf(
        Click(SET_USER_COUNT_LARGER_FRACTION),
        Click(SET_USER_COUNT_INTEGER),
        Click(SET_USER_COUNT_FRACTION),
        Click(ADD_ONE_TO_USER_COUNT),
      ),
      // The document's `count + 1` on the largest integer wraps, as Kotlin's Int does.
      listOf(SetInteger(COUNT, Int.MAX_VALUE), Click(ADD_ONE_TO_USER_COUNT)),
      // A host boolean between a click's fraction and the click's integer on the same variable.
      listOf(
        Click(SET_STEPS_FRACTION),
        SetBoolean(STEPS, true),
        Click(SET_STEPS_FRACTION),
        Click(SET_STEPS_INTEGER),
      ),
      // The float view a fraction left on an integer, carried across a reopen.
      listOf(
        Click(SET_USER_COUNT_FRACTION),
        Reopen,
        SetInteger(COUNT, COUNT_OTHER_THAN_FRACTION_VIEW),
        Reopen,
      ),
      // An equal host write after a click: no change, the click's value stands.
      listOf(
        SetInteger(COUNT, HOST_COUNT),
        Click(SET_USER_COUNT_INTEGER),
        SetInteger(COUNT, HOST_COUNT),
      ),
      // The same for a string, written once bare and once under USER:.
      listOf(
        SetString(TITLE, READY),
        Click(SET_USER_TITLE_FROM_DOCUMENT),
        SetString(user(TITLE), READY),
      ),
      // -0.0 after 0.0 is a change: the controllers compare floats by their bits.
      listOf(SetFloat(LEVEL, 0f), Click(SET_USER_LEVEL), SetFloat(LEVEL, -0f)),
      // A boolean and the integer it stands for are different host values.
      listOf(SetBoolean(FLAG, true), Click(SET_USER_FLAG_OFF), SetInteger(FLAG, FLAG_ON)),
      // An integer written onto a float, carried across a reopen.
      listOf(Click(SET_RATIO_INTEGER), Reopen),
      // Host and document values of every type across reopens and a frame.
      listOf(
        SetColor(ACCENT, HALF_ALPHA_RED_ARGB),
        Click(SET_COUNT_INTEGER),
        Click(SET_LABEL_EMPTY),
        Reopen,
        Frame,
        SetString(LABEL, EMOJI),
        Reopen,
      ),
      // Refused natively and stored by Kotlin, a click, then the native last value again.
      listOf(
        SetFloat(LEVEL, LEVEL_BEFORE_REFUSAL),
        SetFloat(LEVEL, Float.NaN),
        Click(SET_USER_LEVEL),
        SetFloat(LEVEL, LEVEL_BEFORE_REFUSAL),
      ),
      // After the refusal, a value other than the native last one must land on both players.
      listOf(
        SetFloat(LEVEL, LEVEL_BEFORE_REFUSAL),
        SetFloat(LEVEL, Float.NaN),
        Click(SET_USER_LEVEL),
        SetFloat(LEVEL, LEVEL_AFTER_REFUSAL),
      ),
      // The same for a string past the limit.
      listOf(
        SetString(TITLE, READY),
        SetString(TITLE, PAST_LIMIT),
        Click(SET_USER_TITLE_FROM_DOCUMENT),
        SetString(TITLE, READY),
      ),
      // Then that write again: no change on either controller, so the skip's difference stays.
      listOf(
        SetString(TITLE, READY),
        SetString(TITLE, PAST_LIMIT),
        Click(SET_USER_TITLE_FROM_DOCUMENT),
        SetString(TITLE, READY),
        SetString(TITLE, READY),
      ),
      // A reopen after the refusal must carry the native value though the players already differ.
      listOf(SetFloat(LEVEL, LEVEL_BEFORE_REFUSAL), SetFloat(LEVEL, Float.NaN), Reopen),
      // A decomposed string after the composed one is a change: the controllers compare code units.
      listOf(
        SetString(TITLE, COMPOSED_E_ACUTE),
        Click(SET_USER_TITLE_FROM_DOCUMENT),
        SetString(TITLE, DECOMPOSED_E_ACUTE),
      ),
      // A clear restores the document's value, and the same write after it is a change again.
      listOf(SetInteger(COUNT, HOST_COUNT), Clear(COUNT), SetInteger(COUNT, HOST_COUNT)),
      // A clear of a name the host never wrote leaves the click's value: there is no override.
      listOf(Click(SET_USER_COUNT_INTEGER), Clear(COUNT)),
      // A clear after a natively refused write, then a reopen, which the seed merge carries.
      listOf(SetFloat(LEVEL, Float.NaN), Clear(LEVEL), Reopen),
    )
    .mapIndexed { index, ops -> DifferentialOpSequence(sequenceNumber = -(index + 1L), ops) }

/**
 * The names a host writes: declared ones (some also under `USER:`) and ones no variable answers to.
 */
internal object DifferentialHostNames {
  private val INTEGER_WRITES =
    listOf(DifferentialStepKind.SET_INTEGER, DifferentialStepKind.SET_BOOLEAN)
  private val FLOAT_WRITES = listOf(DifferentialStepKind.SET_FLOAT)
  private val STRING_WRITES = listOf(DifferentialStepKind.SET_STRING)
  private val COLOR_WRITES = listOf(DifferentialStepKind.SET_COLOR)
  private val LONG_WRITES = listOf(DifferentialStepKind.SET_LONG)
  private val FLOAT_ARRAY_WRITES = listOf(DifferentialStepKind.SET_FLOAT_ARRAY)

  /** Every host write, in the order the generator draws them. */
  val ALL_WRITES = DifferentialStepKind.entries.filter { it.isHostWrite }

  /** Each name with the writes its variable takes; `USER:steps` and `USER:tint` reach none. */
  val WRITES_BY_NAME: List<Pair<String, List<DifferentialStepKind>>> =
    listOf(
      COUNT to INTEGER_WRITES,
      user(COUNT) to INTEGER_WRITES,
      FLAG to INTEGER_WRITES,
      user(FLAG) to INTEGER_WRITES,
      STEPS to INTEGER_WRITES,
      user(STEPS) to INTEGER_WRITES,
      LEVEL to FLOAT_WRITES,
      user(LEVEL) to FLOAT_WRITES,
      RATIO to FLOAT_WRITES,
      TITLE to STRING_WRITES,
      user(TITLE) to STRING_WRITES,
      LABEL to STRING_WRITES,
      ACCENT to COLOR_WRITES,
      TINT to COLOR_WRITES,
      user(TINT) to COLOR_WRITES,
      SINCE to LONG_WRITES,
      user(SINCE) to LONG_WRITES,
      SAMPLES to FLOAT_ARRAY_WRITES,
      MISSING to ALL_WRITES,
      user(MISSING) to ALL_WRITES,
    )

  /** Every name a host writes or clears. */
  val NAMES: List<String> = WRITES_BY_NAME.map { it.first }
}
