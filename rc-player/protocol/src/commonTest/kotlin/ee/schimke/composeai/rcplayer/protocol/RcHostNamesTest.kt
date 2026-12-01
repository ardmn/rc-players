package ee.schimke.composeai.rcplayer.protocol

import kotlin.test.Test
import kotlin.test.assertEquals

/** How a host name resolves: `RcPlayerState.namedVariable` and the Apple controller both use it. */
class RcHostNamesTest {
  @Test
  fun aNamespacedNameIsTakenAsWrittenEvenWhenItsUserFormIsDeclared() {
    val declared = setOf(RcHostNames.userName(SYSTEM_SCALE))

    assertEquals(
      expected = SYSTEM_SCALE,
      actual = RcHostNames.resolve(name = SYSTEM_SCALE, declaredNames = declared),
    )
  }

  @Test
  fun aBareNameResolvesToItsUserDeclarationFirst() {
    val declared = setOf(COUNT, RcHostNames.userName(COUNT))

    assertEquals(
      expected = RcHostNames.userName(COUNT),
      actual = RcHostNames.resolve(name = COUNT, declaredNames = declared),
    )
  }

  @Test
  fun aBareNameWithoutAUserDeclarationStaysBare() {
    assertEquals(
      expected = COUNT,
      actual = RcHostNames.resolve(name = COUNT, declaredNames = setOf(COUNT)),
    )
    assertEquals(
      expected = COUNT,
      actual = RcHostNames.resolve(name = COUNT, declaredNames = emptySet()),
    )
  }

  @Test
  fun qualifiedPutsOnlyABareNameInTheUserNamespace() {
    assertEquals(expected = USER_COUNT, actual = RcHostNames.qualified(COUNT))
    assertEquals(expected = SYSTEM_SCALE, actual = RcHostNames.qualified(SYSTEM_SCALE))
  }

  private companion object {
    const val COUNT = "count"

    /** As a document declares it: the user namespace, `:`, the name. */
    const val USER_COUNT = "USER:count"
    const val SYSTEM_SCALE = "SYSTEM:scale"
  }
}
