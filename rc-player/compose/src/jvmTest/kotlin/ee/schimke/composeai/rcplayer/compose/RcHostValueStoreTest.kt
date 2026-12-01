package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Apple controller's host-name rule, resolved as `RcPlayerState.namedVariable` resolves. */
class RcHostValueStoreTest {
  @Test
  fun aBareNameResolvesToItsUserDeclaration() {
    assertEquals(expected = USER_COUNT, actual = DECLARED_TYPES.declaredHostName(COUNT))
  }

  @Test
  fun aBareNameDeclaredBareStaysBare() {
    assertEquals(expected = TITLE, actual = DECLARED_TYPES.declaredHostName(TITLE))
  }

  @Test
  fun aNamespacedNameIsTakenAsWritten() {
    assertEquals(expected = SYSTEM_SCALE, actual = DECLARED_TYPES.declaredHostName(SYSTEM_SCALE))
  }

  @Test
  fun aNamespacedNameIsNotTriedBare() {
    assertNull(DECLARED_TYPES.declaredHostName(RcHostNames.userName(TITLE)))
  }

  @Test
  fun anUndeclaredNameIsRefused() {
    assertNull(DECLARED_TYPES.declaredHostName(UNDECLARED))
  }

  @Test
  fun aWriteIsStoredUnderTheResolvedNameOnlyWhenItFitsTheType() {
    val integer = RcNamedValue.Integer(1)

    assertEquals(
      expected = USER_COUNT,
      actual = DECLARED_TYPES.acceptedHostName(name = COUNT, value = integer),
    )
    assertNull(DECLARED_TYPES.acceptedHostName(name = TITLE, value = integer))
  }

  // Ported from
  // RcComposeViewControllerTest.appleControllerReResolvesStoredNamesWhenTheDocumentChanges
  // (iosTest), which drives this store through the Apple controller on a simulator only.
  @Test
  fun attachDropsAStoredValueTheNewDocumentDeclaresWithAnotherType() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE))
    store.set(name = COUNT, value = RcNamedValue.Integer(1))

    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE, USER_COUNT to RcNamedVariable.FLOAT_TYPE))

    assertEquals(expected = emptySet<String>(), actual = store.valuesByDeclaredName.keys)
  }

  // Ported from the same test: a value is carried under the name the new document resolves.
  @Test
  fun attachReKeysAStoredValueUnderTheNewDocumentsResolvedName() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE))
    store.set(name = COUNT, value = RcNamedValue.Integer(2))

    store.attach(mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))

    assertEquals(
      expected = mapOf<String, RcNamedValue>(USER_COUNT to RcNamedValue.Integer(2)),
      actual = store.valuesByDeclaredName,
    )
  }

  // The native backend's attach, which re-keys in name order: the later name's value wins.
  // "count" sorts after "USER:count" by code units, so the bare name's value is kept.
  @Test
  fun attachKeepsTheLaterNamesValueWhenTwoStoredNamesReachOneVariable() {
    val bareNameValue = RcNamedValue.Integer(value = 1)
    val userNameValue = RcNamedValue.Integer(value = 2)
    val store =
      RcHostValueStore(
        valuesByDeclaredName = mutableMapOf(COUNT to bareNameValue, USER_COUNT to userNameValue),
      )

    store.attach(declaredTypes = mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))

    assertEquals(
      expected = mapOf<String, RcNamedValue>(USER_COUNT to bareNameValue),
      actual = store.valuesByDeclaredName,
    )
  }

  // The player observes the map, so an attach that re-keys nothing must not write it.
  @Test
  fun attachLeavesTheMapUnwrittenWhenNoStoredNameChanges() {
    val observedValues = WriteCountingMap()
    val store = RcHostValueStore(valuesByDeclaredName = observedValues)
    store.attach(declaredTypes = mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))
    store.set(name = COUNT, value = RcNamedValue.Integer(value = 1))
    val writesBeforeAttach = observedValues.writes

    store.attach(declaredTypes = mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))

    assertEquals(expected = writesBeforeAttach, actual = observedValues.writes)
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

  // The iOS controller's `setFloatArray` contract: a non-finite value fails `RcFloatList.canHold`.
  @Test
  fun aFloatArrayWithANonFiniteValueIsRefused() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(SAMPLES to RcNamedVariable.FLOAT_ARRAY_TYPE))

    assertFalse(
      store.set(name = SAMPLES, value = RcNamedValue.FloatArrayValue(listOf(1f, Float.NaN))),
    )
    assertTrue(store.set(name = SAMPLES, value = RcNamedValue.FloatArrayValue(listOf(1f, 2f))))
  }

  private companion object {
    const val COUNT = "count"
    val USER_COUNT = RcHostNames.userName(COUNT)
    const val TITLE = "title"
    const val SYSTEM_SCALE = "SYSTEM:scale"
    const val UNDECLARED = "missing"
    const val SAMPLES = "samples"

    val DECLARED_TYPES =
      mapOf(
        USER_COUNT to RcNamedVariable.INT_TYPE,
        TITLE to RcNamedVariable.STRING_TYPE,
        SYSTEM_SCALE to RcNamedVariable.FLOAT_TYPE,
      )
  }
}
