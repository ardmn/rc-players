package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** The Apple controller's host-name rule, resolved as `RcPlayerState.namedVariable` resolves. */
class RcHostNamedValueRuleTest {
  private val declaredTypes =
    mapOf(
      "USER:count" to RcNamedVariable.INT_TYPE,
      "title" to RcNamedVariable.STRING_TYPE,
      "SYSTEM:scale" to RcNamedVariable.FLOAT_TYPE,
    )

  @Test
  fun aBareNameResolvesToItsUserDeclaration() {
    assertEquals("USER:count", declaredTypes.declaredHostName("count"))
  }

  @Test
  fun aBareNameDeclaredBareStaysBare() {
    assertEquals("title", declaredTypes.declaredHostName("title"))
  }

  @Test
  fun aNamespacedNameIsTakenAsWritten() {
    assertEquals("SYSTEM:scale", declaredTypes.declaredHostName("SYSTEM:scale"))
    assertNull(declaredTypes.declaredHostName("USER:title"))
  }

  @Test
  fun anUndeclaredNameIsRefused() {
    assertNull(declaredTypes.declaredHostName("missing"))
  }

  @Test
  fun aWriteIsStoredUnderTheResolvedNameOnlyWhenItFitsTheType() {
    val integer = RcNamedValue.Integer(1)

    assertEquals("USER:count", declaredTypes.acceptedHostName("count", integer))
    assertNull(declaredTypes.acceptedHostName("title", integer))
  }
}
