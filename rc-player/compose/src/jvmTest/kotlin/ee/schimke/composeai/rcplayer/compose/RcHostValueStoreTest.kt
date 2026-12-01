package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcStateData
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Apple controller's host-name rule, resolved as `RcPlayerState.namedVariable` resolves. */
class RcHostValueStoreTest {
  @Test
  fun aBareNameResolvesToItsUserDeclaration() {
    assertEquals(expected = USER_COUNT, actual = DECLARED_VARIABLES.declaredHostName(COUNT))
  }

  @Test
  fun aBareNameDeclaredBareStaysBare() {
    assertEquals(expected = TITLE, actual = DECLARED_VARIABLES.declaredHostName(TITLE))
  }

  @Test
  fun aNamespacedNameIsTakenAsWritten() {
    assertEquals(
      expected = SYSTEM_SCALE,
      actual = DECLARED_VARIABLES.declaredHostName(SYSTEM_SCALE),
    )
  }

  @Test
  fun aNamespacedNameIsNotTriedBare() {
    assertNull(DECLARED_VARIABLES.declaredHostName(RcHostNames.userName(TITLE)))
  }

  @Test
  fun anUndeclaredNameIsRefused() {
    assertNull(DECLARED_VARIABLES.declaredHostName(UNDECLARED))
  }

  @Test
  fun aWriteIsStoredUnderTheResolvedNameOnlyWhenItFitsTheType() {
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
  @Test
  fun attachDropsAStoredValueTheNewDocumentDeclaresWithAnotherType() {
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
  @Test
  fun attachReKeysAStoredValueUnderTheNewDocumentsResolvedName() {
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
  @Test
  fun attachKeepsTheLaterNamesValueWhenTwoStoredNamesReachOneVariable() {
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
  @Test
  fun attachLeavesTheMapUnwrittenWhenNoStoredNameChanges() {
    val observedValues = WriteCountingMap()
    val store = RcHostValueStore(valuesByDeclaredName = observedValues)
    store.attach(declaredVariables = declared(USER_INT_COUNT))
    store.set(name = COUNT, value = RcNamedValue.Integer(value = 1))
    val writesBeforeAttach = observedValues.writes

    store.attach(declaredVariables = declared(USER_INT_COUNT))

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

  // The iOS controller's `setFloatArray` contract: AndroidX writes any float into a list, so
  // NaN and the infinities are taken (`RcFloatList.canHold`).
  @Test
  fun aFloatArrayWithANonFiniteValueIsTaken() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(SAMPLES_ARRAY))

    assertTrue(
      store.set(name = SAMPLES, value = RcNamedValue.FloatArrayValue(listOf(1f, Float.NaN))),
    )
  }

  // AndroidX keeps no override of an integer past `MAX_STATE_DATA`, so neither a write nor a
  // clear of one is accepted (`RcStateData.keepsHostOverride`).
  @Test
  fun aVariablePastTheStateDataBoundRefusesWritesAndClears() {
    val pastTheBound =
      RcNamedVariable(
        id = RcStateData.MAX_STATE_DATA,
        type = RcNamedVariable.INT_TYPE,
        name = COUNT,
      )
    val store = RcHostValueStore(mutableMapOf())
    store.attach(declared(pastTheBound))

    assertFalse(store.set(name = COUNT, value = RcNamedValue.Integer(value = 1)))
    assertFalse(store.clear(COUNT))
  }

  private companion object {
    const val COUNT = "count"
    val USER_COUNT = RcHostNames.userName(COUNT)
    const val TITLE = "title"
    const val SYSTEM_SCALE = "SYSTEM:scale"
    const val UNDECLARED = "missing"
    const val SAMPLES = "samples"

    /** Distinct ids inside AndroidX's state data, which keeps every type's override. */
    const val COUNT_ID = 1
    const val USER_COUNT_ID = 2
    const val TITLE_ID = 3
    const val SYSTEM_SCALE_ID = 4
    const val SAMPLES_ID = 5

    val BARE_INT_COUNT =
      RcNamedVariable(id = COUNT_ID, type = RcNamedVariable.INT_TYPE, name = COUNT)
    val USER_INT_COUNT =
      RcNamedVariable(id = USER_COUNT_ID, type = RcNamedVariable.INT_TYPE, name = USER_COUNT)
    val SAMPLES_ARRAY =
      RcNamedVariable(id = SAMPLES_ID, type = RcNamedVariable.FLOAT_ARRAY_TYPE, name = SAMPLES)

    val DECLARED_VARIABLES =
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
    fun declared(vararg variables: RcNamedVariable): Map<String, RcNamedVariable> =
      variables.associateBy {
        it.name
      }
  }
}
