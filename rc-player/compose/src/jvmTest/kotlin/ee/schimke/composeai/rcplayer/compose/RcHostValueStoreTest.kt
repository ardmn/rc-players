package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcDocumentCapabilities
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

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
    assertNull(DECLARED_TYPES.declaredHostName(DifferentialNames.user(TITLE)))
  }

  @Test
  fun anUndeclaredNameIsRefused() {
    assertNull(DECLARED_TYPES.declaredHostName(UNDECLARED))
  }

  @Test
  fun everyDifferentialHostNameResolvesAsThePlayerStateResolvesIt() {
    val document = RcDocumentCodec.decode(DifferentialDocument.encode())
    val declaredTypes = RcDocumentCapabilities.of(document).namedValues
    val state = RcPlayerState(document)

    val hostNames = DifferentialHostNames.WRITES_BY_NAME.map { it.first }
    hostNames.forEach { name ->
      assertEquals(state.namedVariable(name)?.name, declaredTypes.declaredHostName(name), name)
    }
  }

  @Test
  fun aWriteIsStoredUnderTheResolvedNameOnlyWhenItFitsTheType() {
    val integer = RcNamedValue.Integer(1)

    assertEquals(USER_COUNT, DECLARED_TYPES.acceptedHostName(COUNT, integer))
    assertNull(DECLARED_TYPES.acceptedHostName(TITLE, integer))
  }

  private companion object {
    const val COUNT = "count"
    val USER_COUNT = DifferentialNames.user(COUNT)
    const val TITLE = "title"
    const val SYSTEM_SCALE = "SYSTEM:scale"
    const val UNDECLARED = "missing"
    val DECLARED_TYPES =
      mapOf(
        USER_COUNT to RcNamedVariable.INT_TYPE,
        TITLE to RcNamedVariable.STRING_TYPE,
        SYSTEM_SCALE to RcNamedVariable.FLOAT_TYPE,
      )
  }
}
