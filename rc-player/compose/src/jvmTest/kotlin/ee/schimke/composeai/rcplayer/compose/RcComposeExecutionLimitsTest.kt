package ee.schimke.composeai.rcplayer.compose

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/** The click depth of [RcComposeExecutionLimits], and the 4.20.0 members it keeps. */
class RcComposeExecutionLimitsTest {
  @Test
  fun aDepthBelowZeroIsRejected() {
    for (depth in listOf(-1, Int.MIN_VALUE)) {
      assertFailsWith<IllegalArgumentException>("constructed with $depth") {
        RcComposeExecutionLimits(maximumClickReentrancyDepth = depth)
      }
      assertFailsWith<IllegalArgumentException>("copied with $depth") {
        RcComposeExecutionLimits().copy(maximumClickReentrancyDepth = depth)
      }
    }
    assertEquals(
      0,
      RcComposeExecutionLimits(maximumClickReentrancyDepth = 0).maximumClickReentrancyDepth,
    )
  }

  @Test
  fun theOldConstructorAndCopyOfVersion420StillExistAndDefaultTheDepth() {
    val type = RcComposeExecutionLimits::class.java
    val int = Int::class.javaPrimitiveType
    val limits = RcComposeExecutionLimits(maximumDrawOperations = DRAW_OPERATIONS)

    val constructed = type.getConstructor(int).newInstance(DRAW_OPERATIONS)
    val copied = type.getMethod("copy", int).invoke(limits, OTHER_DRAW_OPERATIONS)
    val constructedByDefault =
      type
        .getDeclaredConstructor(int, int, Class.forName(DEFAULT_CONSTRUCTOR_MARKER))
        .newInstance(0, CONSTRUCTOR_KEEPS_FIRST_PARAMETER, null)
    val copiedByDefault =
      type
        .getMethod("copy\$default", type, int, int, Any::class.java)
        .invoke(null, limits, 0, COPY_KEEPS_FIRST_PARAMETER, null)

    assertEquals(limits, constructed)
    assertEquals(RcComposeExecutionLimits(), constructedByDefault)
    assertEquals(
      DEFAULT_DEPTH,
      (constructed as RcComposeExecutionLimits).maximumClickReentrancyDepth,
    )
    assertEquals(OTHER_DRAW_OPERATIONS, (copied as RcComposeExecutionLimits).maximumDrawOperations)
    assertEquals(DEFAULT_DEPTH, copied.maximumClickReentrancyDepth)
    assertEquals(limits, copiedByDefault)
  }

  @Test
  fun equalityHashCodeAndCopyCoverTheDepth() {
    val limits = RcComposeExecutionLimits(maximumClickReentrancyDepth = CONFIGURED_DEPTH)
    val same = RcComposeExecutionLimits(maximumClickReentrancyDepth = CONFIGURED_DEPTH)
    val other = limits.copy(maximumClickReentrancyDepth = CONFIGURED_DEPTH + 1)

    assertEquals(limits, same)
    assertEquals(limits.hashCode(), same.hashCode())
    assertNotEquals(limits, other)
    assertEquals(CONFIGURED_DEPTH + 1, other.maximumClickReentrancyDepth)
    assertEquals(limits.maximumDrawOperations, other.maximumDrawOperations)
    assertEquals(
      CONFIGURED_DEPTH,
      limits.copy(maximumDrawOperations = DRAW_OPERATIONS).maximumClickReentrancyDepth,
    )
    assertNotEquals(RcComposeExecutionLimits(), limits)
    assertTrue(limits.toString().contains("$CONFIGURED_DEPTH"))
  }

  private companion object {
    /** `MAX_CLICK_REENTRANCY_DEPTH`, CoreDocument.java:1872. */
    const val DEFAULT_DEPTH = 128
    const val CONFIGURED_DEPTH = 4
    const val DRAW_OPERATIONS = 500
    const val OTHER_DRAW_OPERATIONS = 700

    /** Kotlin's default masks: bit 0 set means the first parameter takes its default. */
    const val COPY_KEEPS_FIRST_PARAMETER = 1
    const val CONSTRUCTOR_KEEPS_FIRST_PARAMETER = 1
    const val DEFAULT_CONSTRUCTOR_MARKER = "kotlin.jvm.internal.DefaultConstructorMarker"
  }
}
