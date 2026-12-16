package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals

class RcActionReplayTest {
  @Test
  fun inputsFirstReadsAnIdOnceHoweverOftenListsNameIt() {
    // An outer lookup naming one inner lookup 64 times, the inner naming 64 values.
    val (outerId, innerId) = Pair(0, 1)
    val innerInputs = (2 until 2 + LIST_SIZE).toList()
    val builds = mutableMapOf<Int, Int>()

    val order =
      RcActionReplay.inputsFirst(root = outerId) { id ->
        builds[id] = (builds[id] ?: 0) + 1
        when (id) {
          outerId -> List(LIST_SIZE) { innerId }
          innerId -> innerInputs
          else -> null
        }
      }

    assertEquals(listOf(innerId, outerId), order)
    assertEquals(1, builds[innerId])
  }
}

/** Large enough that reading an id per mention, not per id, shows: 64 x 64 reads. */
private const val LIST_SIZE = 64
