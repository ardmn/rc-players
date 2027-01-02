package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRemark
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Every changeset between every two documents of up to three items: two columns, which nest, and
 * leaves that have a key (a text's id) and leaves that have none (a remark).
 */
val RcChangesetModelCheckTest by testSuite {
  for (remap in listOf(true, false)) {
    test("every small document becomes every other ${if (remap) "with" else "without"} moved ids") {
      val documents = (0..3).flatMap(::forests).map(::Small)
      val broken = ConcurrentHashMap<String, String>()
      val times = ConcurrentHashMap<String, AtomicLong>()
      documents.parallelStream().forEach { previous ->
        for (next in documents) check(previous, next, remap) { rule ->
          times.getOrPut(rule, ::AtomicLong).incrementAndGet()
          val example = "$previous\n  becomes $next"
          broken.merge(rule, example) { a, b ->
            minOf(a, b, compareBy<String> { it.length }.thenBy { it })
          }
        }
      }
      assertTrue(
        broken.isEmpty(),
        broken.entries.joinToString("\n\n", "\n") {
          "${it.key} (${times[it.key]} times)\n  ${it.value}"
        },
      )
    }
  }

  test("whatever the creator says changed, a checked changeset makes the next document") {
    val documents = (0..2).flatMap(::forests).map(::Small)
    val said =
      listOf(emptySet(), setOf(60), setOf(61), setOf(60, 61)).flatMap { changed ->
        listOf(true, false).map { RcCapturedChanges(setOf(60, 61), changed, stableIds = it) }
      }
    val wrong = documents.flatMap { previous ->
      documents
        .filter { next ->
          said.any { captured ->
            val changeset =
              RcChangeset.deriveChecked(previous.index, next.index, captured = captured)
            !RcChangeset.apply(previous.index.bytes, changeset).contentEquals(next.index.bytes)
          }
        }
        .map { "$previous becomes $it" }
    }
    assertEquals(emptyList(), wrong)
  }
}

private fun check(previous: Small, next: Small, remap: Boolean, broken: (String) -> Unit) {
  val table = RcSlotTable.of(previous.index)
  val moved: RcIdRemap
  val result =
    try {
      val changeset = RcChangeset.derive(previous.index, next.index, remap)
      moved = RcChangeset.remapOf(changeset)
      table.apply(changeset)
    } catch (failure: RuntimeException) {
      return broken("a changeset applies (${failure.message})")
    }
  if (!table.bytes().contentEquals(next.index.bytes)) broken("a changeset makes the next document")

  val before = previous.index.remapped(moved).groups()
  fun reported(key: Long?) =
    if (key == null) result.topLevelChanged else key in result.changedGroups
  for ((key, group) in next.groups) {
    // Two groups whose ids moved to the same one cannot be told apart by key.
    val was = before[key]?.takeIf { it.times == 1 } ?: continue
    if (group.within == was.within) {
      if (group.own != was.own && !reported(key)) broken("a changed group is reported")
    } else if (group.within.none(::reported)) {
      broken("a group that came from elsewhere is reported by one it is in")
    }
  }

  // The same table goes on to the version after.
  try {
    table.index()
    table.apply(RcChangeset.derive(next.index, previous.index, remap))
    if (!table.index().bytes.contentEquals(previous.index.bytes))
      broken("a table takes the next changeset")
  } catch (failure: RuntimeException) {
    broken("a table takes the next changeset (${failure.message})")
  }
}

private sealed interface Item

private data class Leaf(val name: String, val operation: RcOperation) : Item {
  override fun toString() = name
}

private data class Column(val id: Int, val children: List<Item>) : Item {
  override fun toString() = "column $id $children"
}

private val LEAVES =
  listOf(
    Leaf("text 50 a", RcTextData(50, "a")),
    Leaf("text 50 b", RcTextData(50, "b")),
    Leaf("text 51 a", RcTextData(51, "a")),
    Leaf("remark x", RcRemark("x")),
    Leaf("remark y", RcRemark("y")),
  )

/** Every list of items that holds [size] items in all. No column is in one twice. */
private fun forests(size: Int): List<List<Item>> =
  every(size).filter { items ->
    val ids = items.flatMap { it.columns() }
    ids.size == ids.toSet().size
  }

private fun Item.columns(): List<Int> =
  if (this is Column) children.flatMap { it.columns() } + id else emptyList()

private fun every(size: Int): List<List<Item>> {
  if (size == 0) return listOf(emptyList())
  val leafFirst = every(size - 1).flatMap { rest -> LEAVES.map { listOf(it) + rest } }
  val columnFirst =
    (0 until size).flatMap { inside ->
      every(inside).flatMap { children ->
        every(size - 1 - inside).flatMap { rest ->
          listOf(60, 61).map { listOf(Column(it, children)) + rest }
        }
      }
    }
  return leafFirst + columnFirst
}

private class Small(val items: List<Item>) {
  val index =
    RcWireIndex.of(RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), write(items))))
  val groups = index.groups()

  override fun toString() = items.toString()

  private fun write(items: List<Item>): List<RcOperation> = items.flatMap { item ->
    when (item) {
      is Leaf -> listOf(item.operation)
      is Column ->
        listOf(RcColumnLayout(item.id, -1, 1, 1, RcFloatWord.literal(0f))) +
          write(item.children) +
          RcNoArg(RcOpcodes.CONTAINER_END)
    }
  }
}

/**
 * [own] is its own bytes, its leaves' and its groups' keys; [within] the keys of those it is in.
 */
private class Group(val own: List<Any>, val within: List<Long?>, val times: Int)

/** Each group by its key, and the top level by null. */
private fun RcWireIndex.groups(): Map<Long?, Group> {
  val tree = RcGroupTree(this)
  val groups = HashMap<Long?, Group>()
  fun own(operation: Int) = bytes.copyOfRange(start(operation), end(operation)).toList()
  fun visit(key: Long?, within: List<Long?>, from: Int, to: Int, head: List<Any>) {
    val own =
      head +
        tree.items(from, to).map { item ->
          if (!tree.opens[item]) own(item)
          else
            tree.key(item).also {
              visit(it, within + key, item + 1, tree.childrenEnd(item), listOf(own(item)))
            }
        }
    groups[key] = Group(own, within, (groups[key]?.times ?: 0) + 1)
  }
  visit(null, emptyList(), 0, operationCount, emptyList())
  return groups
}
