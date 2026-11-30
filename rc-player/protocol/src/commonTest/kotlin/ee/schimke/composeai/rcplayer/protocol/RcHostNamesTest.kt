package ee.schimke.composeai.rcplayer.protocol

import kotlin.test.Test
import kotlin.test.assertEquals

/** How a host name resolves: `RcPlayerState.namedVariable` and the Apple controller both use it. */
class RcHostNamesTest {
  @Test
  fun aNamespacedNameIsTakenAsWrittenEvenWhenItsUserFormIsDeclared() {
    val declared = setOf(RcHostNames.userName(SYSTEM_SCALE))

    assertEquals(SYSTEM_SCALE, RcHostNames.resolve(SYSTEM_SCALE, declared))
  }

  @Test
  fun aBareNameResolvesToItsUserDeclarationFirst() {
    val declared = setOf(COUNT, RcHostNames.userName(COUNT))

    assertEquals(RcHostNames.userName(COUNT), RcHostNames.resolve(COUNT, declared))
  }

  @Test
  fun aBareNameWithoutAUserDeclarationStaysBare() {
    assertEquals(COUNT, RcHostNames.resolve(COUNT, setOf(COUNT)))
    assertEquals(COUNT, RcHostNames.resolve(COUNT, emptySet()))
  }

  @Test
  fun qualifiedPutsOnlyABareNameInTheUserNamespace() {
    assertEquals(USER_COUNT, RcHostNames.qualified(COUNT))
    assertEquals(SYSTEM_SCALE, RcHostNames.qualified(SYSTEM_SCALE))
  }

  private companion object {
    const val COUNT = "count"

    /** As a document declares it: the user namespace, `:`, the name. */
    const val USER_COUNT = "USER:count"
    const val SYSTEM_SCALE = "SYSTEM:scale"
  }
}
