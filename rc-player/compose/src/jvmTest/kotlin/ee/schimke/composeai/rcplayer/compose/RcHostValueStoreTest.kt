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
    assertEquals(USER_COUNT, DECLARED_TYPES.declaredHostName(COUNT))
  }

  @Test
  fun aBareNameDeclaredBareStaysBare() {
    assertEquals(TITLE, DECLARED_TYPES.declaredHostName(TITLE))
  }

  @Test
  fun aNamespacedNameIsTakenAsWritten() {
    assertEquals(SYSTEM_SCALE, DECLARED_TYPES.declaredHostName(SYSTEM_SCALE))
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

    assertEquals(USER_COUNT, DECLARED_TYPES.acceptedHostName(COUNT, integer))
    assertNull(DECLARED_TYPES.acceptedHostName(TITLE, integer))
  }

  // Ported from
  // RcComposeViewControllerTest.appleControllerReResolvesStoredNamesWhenTheDocumentChanges
  // (iosTest), which drives this store through the Apple controller on a simulator only.
  @Test
  fun attachDropsAStoredValueTheNewDocumentDeclaresWithAnotherType() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE))
    store.set(COUNT, RcNamedValue.Integer(1))

    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE, USER_COUNT to RcNamedVariable.FLOAT_TYPE))

    assertEquals(emptySet<String>(), store.valuesByDeclaredName.keys)
  }

  // Ported from the same test: a value is carried under the name the new document resolves.
  @Test
  fun attachReKeysAStoredValueUnderTheNewDocumentsResolvedName() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(COUNT to RcNamedVariable.INT_TYPE))
    store.set(COUNT, RcNamedValue.Integer(2))

    store.attach(mapOf(USER_COUNT to RcNamedVariable.INT_TYPE))

    assertEquals(
      mapOf<String, RcNamedValue>(USER_COUNT to RcNamedValue.Integer(2)),
      store.valuesByDeclaredName,
    )
  }

  // The iOS controller's `setFloatArray` contract: a non-finite value fails `RcFloatList.canHold`.
  @Test
  fun aFloatArrayWithANonFiniteValueIsRefused() {
    val store = RcHostValueStore(mutableMapOf())
    store.attach(mapOf(SAMPLES to RcNamedVariable.FLOAT_ARRAY_TYPE))

    assertFalse(store.set(SAMPLES, RcNamedValue.FloatArrayValue(listOf(1f, Float.NaN))))
    assertTrue(store.set(SAMPLES, RcNamedValue.FloatArrayValue(listOf(1f, 2f))))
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
