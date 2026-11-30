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
  @Test
  fun attachKeepsTheLaterNamesValueWhenTwoStoredNamesReachOneVariable() {
    val store =
      RcHostValueStore(
        valuesByDeclaredName =
          mutableMapOf(
            COUNT to RcNamedValue.Integer(value = 1),
            USER_COUNT to RcNamedValue.Text(value = TITLE),
          ),
      )

    store.attach(declaredTypes = mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))

    assertEquals(
      expected = mapOf<String, RcNamedValue>(USER_COUNT to RcNamedValue.Integer(value = 1)),
      actual = store.valuesByDeclaredName,
    )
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
