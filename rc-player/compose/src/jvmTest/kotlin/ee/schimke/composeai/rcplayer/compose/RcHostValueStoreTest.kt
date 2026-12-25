package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Apple controller's host-name rule, resolved as `RcPlayerState.namedVariable` resolves. */
val RcHostValueStoreTest by testSuite {
  test("a bare name resolves to its user declaration") {
    assertEquals(expected = USER_COUNT, actual = DECLARED_VARIABLES.declaredHostName(COUNT))
  }

  test("a bare name declared bare stays bare") {
    assertEquals(expected = TITLE, actual = DECLARED_VARIABLES.declaredHostName(TITLE))
  }

  test("a namespaced name is taken as written") {
    assertEquals(
      expected = SYSTEM_SCALE,
      actual = DECLARED_VARIABLES.declaredHostName(SYSTEM_SCALE),
    )
  }

  test("a namespaced name is not tried bare") {
    assertNull(DECLARED_VARIABLES.declaredHostName(RcHostNames.userName(TITLE)))
  }

  test("an undeclared name is refused") {
    assertNull(DECLARED_VARIABLES.declaredHostName(UNDECLARED))
  }

  test("a write is stored under the resolved name only when it fits the type") {
    val integer = RcNamedValue.Integer(1)

    assertEquals(
      expected = USER_COUNT,
      actual = DECLARED_VARIABLES.acceptedHostName(name = COUNT, value = integer),
    )
    assertNull(DECLARED_VARIABLES.acceptedHostName(name = TITLE, value = integer))
  }

  // Ported from
  // RcComposeViewControllerTest.appleControllerReResolvesStoredNamesWhenTheDocumentChanges
  // (iosTest), which drives this store through the Apple controller on a simulator only.
  test("attach drops a stored value the new document declares with another type") {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(BARE_INT_COUNT))
    store.set(name = COUNT, value = RcNamedValue.Integer(1))

    store.attach(
      declared(
        RcNamedVariable(id = COUNT_ID, type = RcNamedVariable.INT_TYPE, name = COUNT),
        RcNamedVariable(id = USER_COUNT_ID, type = RcNamedVariable.FLOAT_TYPE, name = USER_COUNT),
      ),
    )

    assertEquals(expected = emptySet<String>(), actual = store.valuesByDeclaredName.keys)
  }

  // Ported from the same test: a value is carried under the name the new document resolves.
  test("attach re keys a stored value under the new documents resolved name") {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(BARE_INT_COUNT))
    store.set(name = COUNT, value = RcNamedValue.Integer(2))

    store.attach(declared(USER_INT_COUNT))

    assertEquals(
      expected = mapOf<String, RcNamedValue>(USER_COUNT to RcNamedValue.Integer(2)),
      actual = store.valuesByDeclaredName,
    )
  }

  // The native backend's attach, which re-keys in name order: the later name's value wins.
  // "count" sorts after "USER:count" by code units, so the bare name's value is kept.
  test("attach keeps the later names value when two stored names reach one variable") {
    val bareNameValue = RcNamedValue.Integer(value = 1)
    val userNameValue = RcNamedValue.Integer(value = 2)
    val store =
      RcHostValueStore(
        valuesByDeclaredName = mutableMapOf(COUNT to bareNameValue, USER_COUNT to userNameValue),
      )

    store.attach(declaredVariables = declared(USER_INT_COUNT))

    assertEquals(
      expected = mapOf<String, RcNamedValue>(USER_COUNT to bareNameValue),
      actual = store.valuesByDeclaredName,
    )
  }

  // The player observes the map, so an attach that re-keys nothing must not write it.
  test("attach leaves the map unwritten when no stored name changes") {
    val observedValues = WriteCountingMap()
    val store = RcHostValueStore(valuesByDeclaredName = observedValues)
    store.attach(declaredVariables = declared(USER_INT_COUNT))
    store.set(name = COUNT, value = RcNamedValue.Integer(value = 1))
    val writesBeforeAttach = observedValues.writes

    store.attach(declaredVariables = declared(USER_INT_COUNT))

    assertEquals(expected = writesBeforeAttach, actual = observedValues.writes)
  }

  // The iOS controller's `setFloatArray` contract: AndroidX writes any float into a list, so
  // NaN and the infinities are taken (`RcFloatList.canHold`).
  test("a float array with a non finite value is taken") {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(SAMPLES_ARRAY))

    assertTrue(
      store.set(name = SAMPLES, value = RcNamedValue.FloatArrayValue(listOf(1f, Float.NaN))),
    )
  }

  // The map-backed player keeps a declared host value independently of AndroidX's array bound.
  test("a variable past the state data bound accepts writes and clears") {
    val pastTheBound =
      RcNamedVariable(
        id = PAST_ANDROIDX_STATE_DATA,
        type = RcNamedVariable.INT_TYPE,
        name = COUNT,
      )
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(pastTheBound))

    assertTrue(store.set(name = COUNT, value = RcNamedValue.Integer(value = 1)))
    assertTrue(store.clear(COUNT))
  }
}

/** A map that counts the writes a reader of it would observe. */
private class WriteCountingMap : HashMap<String, RcNamedValue>() {
  var writes = 0
    private set

  override fun put(key: String, value: RcNamedValue): RcNamedValue? {
    writes++
    return super.put(key, value)
  }

  override fun putAll(from: Map<out String, RcNamedValue>) {
    writes++
    super.putAll(from)
  }

  override fun remove(key: String): RcNamedValue? {
    writes++
    return super.remove(key)
  }

  override fun clear() {
    writes++
    super.clear()
  }
}

private const val COUNT = "count"

private val USER_COUNT = RcHostNames.userName(COUNT)

private const val TITLE = "title"

private const val SYSTEM_SCALE = "SYSTEM:scale"

private const val UNDECLARED = "missing"

private const val SAMPLES = "samples"

/** Distinct ids inside AndroidX's state data, which keeps every type's override. */
private const val COUNT_ID = 1

private const val USER_COUNT_ID = 2

private const val TITLE_ID = 3

private const val SYSTEM_SCALE_ID = 4

private const val SAMPLES_ID = 5

private const val PAST_ANDROIDX_STATE_DATA = 10_000

private val BARE_INT_COUNT =
  RcNamedVariable(id = COUNT_ID, type = RcNamedVariable.INT_TYPE, name = COUNT)

private val USER_INT_COUNT =
  RcNamedVariable(id = USER_COUNT_ID, type = RcNamedVariable.INT_TYPE, name = USER_COUNT)

private val SAMPLES_ARRAY =
  RcNamedVariable(id = SAMPLES_ID, type = RcNamedVariable.FLOAT_ARRAY_TYPE, name = SAMPLES)

private val DECLARED_VARIABLES =
  declared(
    USER_INT_COUNT,
    RcNamedVariable(id = TITLE_ID, type = RcNamedVariable.STRING_TYPE, name = TITLE),
    RcNamedVariable(
      id = SYSTEM_SCALE_ID,
      type = RcNamedVariable.FLOAT_TYPE,
      name = SYSTEM_SCALE,
    ),
  )

/** [variables] as a document declares them, by name. */
private fun declared(vararg variables: RcNamedVariable): Map<String, RcNamedVariable> =
  variables.associateBy {
    it.name
  }
