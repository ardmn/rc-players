@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.Limits
import androidx.compose.remote.core.RemoteComposeState
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.VariableSupport
import androidx.compose.remote.core.operations.DataDynamicListFloat
import androidx.compose.remote.core.operations.FloatExpression
import androidx.compose.remote.core.operations.ShaderData
import androidx.compose.remote.core.operations.UpdateDynamicFloatList
import androidx.compose.remote.core.operations.Utils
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
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Test

/**
 * Host values AndroidX's `setNamed*Override` accept, run through AndroidX remote-core's
 * `RemoteComposeState`, with the player held to its answers.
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
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking),
  // host side only: the player keeps a document's own write past the bound, which `update*` drops.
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
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking),
  // host side only: the player keeps a document's own write past the bound, which `update*` drops.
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
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking),
  // host side only: the player keeps a document's own write past the bound, which `update*` drops.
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
   * AndroidX writes only a value `!=` the one it holds (RemoteComposeState.java:319), so a host's
   * -0.0 over a 0.0 leaves the 0.0.
   */
  @Test
  fun aHostZeroOverAZeroKeepsTheZerosSign() {
    val androidxState = RemoteComposeState()
    val player = RcPlayerState(floatDocument())

    androidxState.overrideFloat(ID, -0f)
    player.setNamedValue(HOST_FLOAT, RcNamedValue.FloatValue(-0f))

    assertEquals(androidxState.getFloat(ID).toRawBits(), player.float(ID)?.toRawBits())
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

  // --- Player documents ---

  private fun floatDocument() =
    document(
      RcFloatConstant(ID, RcFloatWord.literal(0f)),
      RcNamedVariable(ID, RcNamedVariable.FLOAT_TYPE, HOST_FLOAT),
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
  private fun reference(id: Int) = RcFloatWord(Utils.asNan(id).toRawBits())

  companion object {
    // Document ids: any distinct ids above the system variables.
    private const val ID = 42
    private const val LIST = 70

    /** The host names of the variables at [ID] and [LIST], in the domain host names resolve to. */
    private val HOST_FLOAT = RcHostNames.userName("x")
    private val HOST_SERIES = RcHostNames.userName("series")

    /** The ids `testBoundsChecking` writes: the first past `Limits.MAX_STATE_DATA`, and -1. */
    private val OUTSIDE_STATE_DATA = listOf(Limits.MAX_STATE_DATA, -1)

    /** The host name of the one variable a bounds test's document declares. */
    private val BOUNDS_NAME = RcHostNames.userName("bounds")

    /** The text `testBoundsChecking` writes. */
    private const val BOUNDS_TEXT = "test"

    /** A dynamic list's size and the index written into it: any index inside the list. */
    private const val LIST_SIZE = 2f
    private const val WRITTEN_INDEX = 1f

    /** Past `Int.MAX_VALUE`, where Java's `(int)` view saturates. */
    private const val PAST_INT_MAX = 3e9f

    /** A fraction each way, which Java's `(int)` view truncates toward zero. */
    private const val POSITIVE_WITH_FRACTION = 1.75f
    private const val NEGATIVE_WITH_FRACTION = -2.75f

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
        POSITIVE_WITH_FRACTION,
        NEGATIVE_WITH_FRACTION,
        PAST_INT_MAX,
        -PAST_INT_MAX,
        Float.MAX_VALUE,
        Float.MIN_VALUE,
      )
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
