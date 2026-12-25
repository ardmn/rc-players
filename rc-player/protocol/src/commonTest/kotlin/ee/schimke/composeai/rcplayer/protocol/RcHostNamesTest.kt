package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

/** How a host name resolves: `RcPlayerState.namedVariable` and the Apple controller both use it. */
val RcHostNamesTest by testSuite {
  test("a namespaced name is taken as written even when its user form is declared") {
    val declared = setOf(RcHostNames.userName(SYSTEM_SCALE))

    assertEquals(
      expected = SYSTEM_SCALE,
      actual = RcHostNames.resolve(name = SYSTEM_SCALE, declaredNames = declared),
    )
  }

  test("a bare name resolves to its user declaration first") {
    val declared = setOf(COUNT, RcHostNames.userName(COUNT))

    assertEquals(
      expected = RcHostNames.userName(COUNT),
      actual = RcHostNames.resolve(name = COUNT, declaredNames = declared),
    )
  }

  test("a bare name without a user declaration stays bare") {
    assertEquals(
      expected = COUNT,
      actual = RcHostNames.resolve(name = COUNT, declaredNames = setOf(COUNT)),
    )
    assertEquals(
      expected = COUNT,
      actual = RcHostNames.resolve(name = COUNT, declaredNames = emptySet()),
    )
  }

  test("qualified puts only a bare name in the user namespace") {
    assertEquals(expected = USER_COUNT, actual = RcHostNames.qualified(COUNT))
    assertEquals(expected = SYSTEM_SCALE, actual = RcHostNames.qualified(SYSTEM_SCALE))
  }
}

private const val COUNT = "count"

/** As a document declares it: the user namespace, `:`, the name. */
private const val USER_COUNT = "USER:count"

private const val SYSTEM_SCALE = "SYSTEM:scale"
