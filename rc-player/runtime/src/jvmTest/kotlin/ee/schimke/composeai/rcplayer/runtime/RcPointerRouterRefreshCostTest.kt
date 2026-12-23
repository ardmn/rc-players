package ee.schimke.composeai.rcplayer.runtime

import java.util.AbstractList
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * What a move and a semantic click read of the layout's modifier list when it did not change: the
 * list once, no copy of it into an array, and each element a bounded number of times. It counts
 * reads, not time.
 */
class RcPointerRouterRefreshCostTest {
  @Test
  fun anUnchangedModifierListIsNotCopiedAtAMove() {
    val modifiers =
      CopyCountingList(
        List(MODIFIER_COUNT) {
          RcClickModifier(key = it, type = RcClickActionType.SINGLE, config = androidxDefaultConfig)
        },
      )
    val router = RcPointerRouter(InPlaceModifiersTarget(modifiers))
    router.down(timeMillis = PLAYER_UPTIME_MILLIS, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    val copiesAtTheDown = modifiers.copies

    repeat(MOVE_COUNT) {
      router.move(
        timeMillis = PLAYER_UPTIME_MILLIS + it + 1,
        x = INSIDE_X,
        y = INSIDE_Y,
        pointer = 0,
      )
    }

    assertEquals(copiesAtTheDown, modifiers.copies)
  }

  @Test
  fun aMoveReadsTheModifierListOnceAndEachElementAtMostTwice() {
    val modifiers = CopyCountingList(singles(MODIFIER_COUNT))
    val target = ReadCountingTarget(modifiers)
    val router = RcPointerRouter(target)
    router.down(timeMillis = PLAYER_UPTIME_MILLIS, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    val listReadsAtTheDown = target.listReads
    val elementReadsAtTheDown = modifiers.elementReads

    repeat(MOVE_COUNT) {
      router.move(
        timeMillis = PLAYER_UPTIME_MILLIS + it + 1,
        x = INSIDE_X,
        y = INSIDE_Y,
        pointer = 0,
      )
    }

    assertEquals(MOVE_COUNT, target.listReads - listReadsAtTheDown)
    assertTrue(
      modifiers.elementReads - elementReadsAtTheDown <=
        ELEMENT_READS_PER_EVENT_AT_MOST * MODIFIER_COUNT * MOVE_COUNT,
    )
  }

  @Test
  fun aSemanticClickReadsTheModifierListOnceAndEachElementAtMostTwice() {
    val modifiers = CopyCountingList(singles(MODIFIER_COUNT))
    val target = ReadCountingTarget(modifiers)

    val clicks = RcPointerRouter(target).semanticClick(target.key)

    assertEquals(List(MODIFIER_COUNT) { MODIFIER_COUNT - 1 - it }, clicks.map { it.modifierKey })
    assertEquals(1, target.listReads)
    assertTrue(modifiers.elementReads <= ELEMENT_READS_PER_EVENT_AT_MOST * MODIFIER_COUNT)
  }

  private fun singles(count: Int) =
    List(count) {
      RcClickModifier(key = it, type = RcClickActionType.SINGLE, config = androidxDefaultConfig)
    }

  /** A target whose modifier list getter counts its reads. */
  private class ReadCountingTarget(private val modifiersOfTarget: List<RcClickModifier>) :
    RcClickTarget by InPlaceModifiersTarget(modifiersOfTarget) {
    var listReads = 0
      private set

    override val modifiers: List<RcClickModifier>
      get() {
        listReads++
        return modifiersOfTarget
      }
  }

  /** A list that counts the copies into an array and the element reads. */
  private class CopyCountingList(private val elements: List<RcClickModifier>) :
    AbstractList<RcClickModifier>() {
    var copies = 0
      private set

    var elementReads = 0
      private set

    override val size: Int
      get() = elements.size

    override fun get(index: Int): RcClickModifier {
      elementReads++
      return elements[index]
    }

    override fun toArray(): Array<Any?> {
      copies++
      return elements.toTypedArray()
    }
  }

  private companion object {
    /** Many modifiers on one component: a quadratic refresh per event shows at this size. */
    const val MODIFIER_COUNT = 8000
    const val MOVE_COUNT = 20

    /** A comparison with the held copy, and one more for a step that visits each modifier. */
    const val ELEMENT_READS_PER_EVENT_AT_MOST = 2
  }
}
