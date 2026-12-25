package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * The host overrides the embedded AndroidX player grew beyond the scalar ones: booleans (an integer
 * name holding 1 or 0), float arrays, and the `USER:` namespace an unqualified name resolves into.
 */
val RcNamedValueOverrideTest by testSuite {
  test("a boolean override writes one or zero to an integer name") {
    val state = RcPlayerState(document())

    state.setNamedValue("USER:enabled", RcNamedValue.BooleanValue(true))
    assertEquals(1, state.integer(50))

    state.setNamedValue("USER:enabled", RcNamedValue.BooleanValue(false))
    assertEquals(0, state.integer(50))
  }

  test("a float array override replaces the list and clearing restores the authored one") {
    val state = RcPlayerState(document())
    assertEquals(RcNamedValue.FloatArrayValue(listOf(1f, 2f)), state.namedValue(SERIES_NAME))

    state.setNamedValue(SERIES_NAME, RcNamedValue.FloatArrayValue(listOf(5f, 6f, 7f)))
    assertEquals(listOf(5f, 6f, 7f), state.floatValues(SERIES_ID)?.toList())

    state.clearNamedValue(SERIES_NAME)
    assertEquals(listOf(1f, 2f), state.floatValues(SERIES_ID)?.toList())
  }

  test("a float array override in the array region past the state data ids is kept") {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcFloatList(id = NAN_MAP_START_ARRAY, values = listOf(RcFloatWord.literal(1f))),
            RcNamedVariable(
              id = NAN_MAP_START_ARRAY,
              type = RcNamedVariable.FLOAT_ARRAY_TYPE,
              name = SERIES_NAME,
            ),
          ),
        ),
      )

    state.setNamedValue(SERIES_NAME, RcNamedValue.FloatArrayValue(listOf(5f, 6f)))

    assertEquals(listOf(5f, 6f), state.floatValues(NAN_MAP_START_ARRAY)?.toList())
  }

  // The map-backed player keeps host values at declared ids beyond AndroidX's array-backed limit.
  test("a colour override past the state data ids is kept") {
    val state =
      stateDeclaring(
        RcColorConstant(id = FIRST_ID_PAST_STATE_DATA, argb = DOCUMENT_COLOR),
        RcNamedVariable(
          id = FIRST_ID_PAST_STATE_DATA,
          type = RcNamedVariable.COLOR_TYPE,
          name = BOUNDS_NAME,
        ),
      )

    state.setNamedValue(BOUNDS_NAME, RcNamedValue.Color(HOST_COLOR))

    assertEquals(HOST_COLOR, state.color(FIRST_ID_PAST_STATE_DATA))
  }

  test("a long override past the state data ids is kept") {
    val state =
      stateDeclaring(
        RcLongConstant(id = FIRST_ID_PAST_STATE_DATA, value = DOCUMENT_LONG),
        RcNamedVariable(
          id = FIRST_ID_PAST_STATE_DATA,
          type = RcNamedVariable.LONG_TYPE,
          name = BOUNDS_NAME,
        ),
      )

    state.setNamedValue(BOUNDS_NAME, RcNamedValue.LongValue(HOST_LONG))

    assertEquals(HOST_LONG, state.long(FIRST_ID_PAST_STATE_DATA))
  }

  test("a float override past the AndroidX state data bound is kept") {
    val state =
      stateDeclaring(
        RcFloatConstant(id = FIRST_ID_PAST_STATE_DATA, value = RcFloatWord.literal(DOCUMENT_FLOAT)),
        RcNamedVariable(
          id = FIRST_ID_PAST_STATE_DATA,
          type = RcNamedVariable.FLOAT_TYPE,
          name = BOUNDS_NAME,
        ),
      )

    state.setNamedValue(BOUNDS_NAME, RcNamedValue.FloatValue(HOST_FLOAT))

    assertEquals(HOST_FLOAT, state.float(FIRST_ID_PAST_STATE_DATA))
  }

  /**
   * An array past AndroidX's float-list cap (DataListFloat.java:115) is ignored, not thrown: a
   * host's map reaches here from inside composition, where a throw crashes the app.
   */
  test("a float array no float list could hold is ignored") {
    val state = RcPlayerState(document())
    for (values in floatArraysPastTheListCap) {
      state.setNamedValue(SERIES_NAME, RcNamedValue.FloatArrayValue(values))
      assertEquals(listOf(1f, 2f), state.floatValues(SERIES_ID)?.toList())
    }
    state.setNamedValue(
      SERIES_NAME,
      RcNamedValue.FloatArrayValue(List(RcFloatList.MAX_VALUES) { 1f }),
    )
    assertEquals(RcFloatList.MAX_VALUES, state.floatValues(SERIES_ID)?.size)
  }

  /** A host's map seeded at construction is read the same way: an invalid array is ignored. */
  test("an invalid float array in the seeded map is ignored") {
    for (values in floatArraysPastTheListCap) {
      val state =
        RcPlayerState(
          document(),
          namedValues = mapOf(SERIES_NAME to RcNamedValue.FloatArrayValue(values)),
        )
      assertEquals(listOf(1f, 2f), state.floatValues(SERIES_ID)?.toList())
    }
  }

  /** A value of another type is still the caller's error, as before float arrays existed. */
  test("a value of another type still throws") {
    val state = RcPlayerState(document())
    assertFailsWith<IllegalArgumentException> {
      state.setNamedValue(SERIES_NAME, RcNamedValue.FloatValue(1f))
    }
  }

  /**
   * Any value is one a float list holds: AndroidX's `UpdateDynamicFloatList` writes NaN or an
   * infinity into a list as given, so a host's array may carry them too.
   */
  test("a float array of non finite values replaces the list") {
    val state = RcPlayerState(document())
    val values = listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, -0f)

    state.setNamedValue(SERIES_NAME, RcNamedValue.FloatArrayValue(values))

    assertEquals(values.map(Float::toRawBits), state.floatValues(SERIES_ID)?.map(Float::toRawBits))
  }

  test("an unqualified name resolves into the user namespace first") {
    val state = RcPlayerState(document())

    state.setNamedValue("enabled", RcNamedValue.BooleanValue(true))
    state.setNamedValue("series", RcNamedValue.FloatArrayValue(listOf(9f)))

    assertEquals(1, state.integer(50))
    assertEquals(listOf(9f), state.floatValues(SERIES_ID)?.toList())
    assertEquals(RcNamedValue.Integer(1), state.namedValue("enabled"))
  }

  test("an undeclared user name falls back to the plain one and a colon is used as is") {
    val state = RcPlayerState(document())

    state.setNamedValue("plain", RcNamedValue.FloatValue(8f))
    state.setNamedValue("OTHER:plain", RcNamedValue.FloatValue(9f))

    assertEquals(RcNamedValue.FloatValue(8f), state.namedValue("plain"))
    assertEquals(RcNamedValue.FloatValue(9f), state.namedValue("OTHER:plain"))
  }

  test("an override of a dynamic list survives the document replaying its declaration") {
    // The document owns a 2-slot dynamic list; the host overrides it with three values. Replaying
    // the declaration each frame resizes the document's list, and must not resize the override.
    val declaration = RcDynamicFloatList(60, RcFloatWord.literal(2f))
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(declaration, RcNamedVariable(60, RcNamedVariable.FLOAT_ARRAY_TYPE, "USER:dyn")),
        ),
        mapOf("USER:dyn" to RcNamedValue.FloatArrayValue(listOf(1f, 2f, 3f))),
      )

    state.applyDataOperation(declaration)
    assertEquals(listOf(1f, 2f, 3f), state.floatValues(60)?.toList())

    state.clearNamedValue("dyn")
    state.applyDataOperation(declaration)
    assertEquals(listOf(0f, 0f), state.floatValues(60)?.toList())
  }

  /**
   * A named colour whose default is not a constant is the output of a colour expression. The
   * expression runs again whenever content state is replayed, and must not replace a host override:
   * AndroidX's `RemoteComposeState.updateColor` returns early for an overridden id.
   */
  test("a colour override survives the expression that defaults it and clearing hands it back") {
    val red = 0xffff0000.toInt()
    val blue = 0xff0000ff.toInt()
    val expression =
      RcColorExpression(
        61,
        RcColorExpression.ID_ID_INTERPOLATE,
        60,
        60,
        RcFloatWord.literal(0f).bits,
      )
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcColorConstant(60, red),
            expression,
            RcNamedVariable(61, RcNamedVariable.COLOR_TYPE, "USER:accent"),
          ),
        ),
      )
    state.applyColorExpression(expression)
    assertEquals(red, state.color(61))

    state.setNamedValue("USER:accent", RcNamedValue.Color(blue))
    state.applyColorExpression(expression)
    assertEquals(blue, state.color(61))

    state.clearNamedValue("USER:accent")
    state.applyColorExpression(expression)
    assertEquals(red, state.color(61))
  }
}

/** The document's float-array variable: its id and its host name. */
private const val SERIES_ID = 51

private val SERIES_NAME = RcHostNames.userName("series")

/** `NanMap.ID_REGION_ARRAY` and `START_VARIABLE_ID` (NanMap.java:101, 109 at 66ea9cc4). */
private const val NAN_MAP_ID_REGION_ARRAY = 0x200000

private const val NAN_MAP_START_VARIABLE_ID = 42

/**
 * The first id AndroidX's writer gives a float list, `NanMap.START_ARRAY`:
 * https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/NanMap.java#L103
 */
private const val NAN_MAP_START_ARRAY = NAN_MAP_ID_REGION_ARRAY + NAN_MAP_START_VARIABLE_ID

/** The first id past AndroidX's `Limits.MAX_STATE_DATA`. */
private const val FIRST_ID_PAST_STATE_DATA = 10_000

/** The host name the bounds documents declare, and the values document and host give it. */
private val BOUNDS_NAME = RcHostNames.userName("bounds")

private const val DOCUMENT_COLOR = 0xffff0000.toInt()

private const val HOST_COLOR = 0xff0000ff.toInt()

private const val DOCUMENT_LONG = 1L

private const val HOST_LONG = 2L

private const val DOCUMENT_FLOAT = 1f

private const val HOST_FLOAT = 2f

private fun document() =
  RcDocument(
    RcHeader(RcVersion(0, 1, 0)),
    listOf(
      RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:enabled"),
      RcFloatList(SERIES_ID, listOf(RcFloatWord.literal(1f), RcFloatWord.literal(2f))),
      RcNamedVariable(SERIES_ID, RcNamedVariable.FLOAT_ARRAY_TYPE, SERIES_NAME),
      RcFloatConstant(52, RcFloatWord.literal(3f)),
      RcNamedVariable(52, RcNamedVariable.FLOAT_TYPE, "plain"),
      RcFloatConstant(53, RcFloatWord.literal(4f)),
      RcNamedVariable(53, RcNamedVariable.FLOAT_TYPE, "OTHER:plain"),
    ),
  )

private fun stateDeclaring(vararg operations: RcOperation) =
  RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), operations.toList()))

private val floatArraysPastTheListCap = listOf(List(RcFloatList.MAX_VALUES + 1) { 1f })
