package ee.schimke.composeai.rcdata.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcdata.set
import kotlin.test.assertEquals

private val SOURCE = RcDataSource(42, "rows", "json", ByteArray(0))

private fun rows(vararg rows: String) = """{"rows":[${rows.joinToString(",")}]}"""

private fun row(id: String, n: Int) = """{"id":"$id","n":$n}"""

private fun at(id: String) = rcDataPath(".rows[id=$id]")

private fun RcDataSources.shown() = data(SOURCE)?.encode()?.decodeToString()

/** What a document's own write of [n] at [path] does. */
private fun RcDataSources.wrote(path: String, n: Int) {
  val value = RcDataScalar.Integer(n)
  write(SOURCE, rcDataPath(path), value, data(SOURCE)!!.set(rcDataPath(path), value)!!)
}

val RcDataSourcesTest by testSuite {
  val feed =
    RcDataFeed("rows", RcJson, RcJson.parse(rows(row("a", 1), row("b", 2)).encodeToByteArray()))
  val eight = RcDataScalar.Integer(8)
  for ((name, path) in listOf("place" to ".rows[0].n", "key" to ".rows[id=a].n")) {
    for ((change, expected) in
      listOf(
        RcDataChange.Set(rcDataPath(".rows[id=a].n"), eight) to rows(row("a", 8), row("b", 2)),
        RcDataChange.Set(rcDataPath(".rows[0].n"), eight) to rows(row("a", 8), row("b", 2)),
        RcDataChange.Set(rcDataPath(".rows[id=b].n"), eight) to rows(row("a", 5), row("b", 8)),
        RcDataChange.Put(at("c"), row("c", 3).encodeToByteArray(), "a") to
          rows(row("c", 3), row("a", 5), row("b", 2)),
        RcDataChange.Move(at("a")) to rows(row("b", 2), row("a", 5)),
        RcDataChange.Remove(at("a")) to rows(row("b", 2)),
      )) {
      test("a write by $name, then $change") {
        val sources = RcDataSources()
        sources.apply(feed.snapshot())
        sources.wrote(path, 5)
        assertEquals(rows(row("a", 5), row("b", 2)), sources.shown())
        sources.apply(feed.changed(change).since(feed.revision)!!)
        assertEquals(expected, sources.shown())
      }
    }
  }

  test("a whole value replaces what was written") {
    val sources = RcDataSources()
    sources.apply(feed.snapshot())
    sources.wrote(".rows[0].n", 5)
    sources.apply(RcDataFeed("rows", RcJson, feed.value).snapshot())
    assertEquals(rows(row("a", 1), row("b", 2)), sources.shown())
  }

  for ((name, first) in listOf("before the data" to true, "after it" to false)) {
    test("an earlier held write does not show again once a later one is answered, $name") {
      val sources = RcDataSources()
      sources.apply(feed.snapshot())
      val path = rcDataPath(".rows[id=a].n")
      val earlier = sources.hold("rows", path, RcDataScalar.Integer(3))!!
      val later = sources.hold("rows", path, RcDataScalar.Integer(4))!!
      val next = feed.changed(RcDataChange.Set(path, RcDataScalar.Integer(4)))
      if (first) later.release(next.revision)
      sources.apply(next.since(feed.revision)!!)
      if (!first) later.release(next.revision)
      assertEquals(rows(row("a", 4), row("b", 2)), sources.shown())
      earlier.release(next.revision)
      assertEquals(rows(row("a", 4), row("b", 2)), sources.shown())
    }
  }

  test("an earlier held write shows again when a later one is refused") {
    val sources = RcDataSources()
    sources.apply(feed.snapshot())
    val path = rcDataPath(".rows[id=a].n")
    sources.hold("rows", path, RcDataScalar.Integer(3))
    sources.hold("rows", path, RcDataScalar.Integer(4))!!.release()
    assertEquals(rows(row("a", 3), row("b", 2)), sources.shown())
  }

  for ((change, expected) in
    listOf(
      RcDataChange.Move(at("a")) to rows(row("b", 2), row("a", 5)),
      RcDataChange.Remove(at("a")) to rows(row("b", 2)),
      RcDataChange.Put(at("c"), row("c", 3).encodeToByteArray(), "a") to
        rows(row("c", 3), row("a", 5), row("b", 2)),
    )) {
    test("a held write by place stays with its row after $change") {
      val sources = RcDataSources()
      sources.apply(feed.snapshot())
      sources.hold("rows", rcDataPath(".rows[0].n"), RcDataScalar.Integer(5))
      sources.apply(feed.changed(change).since(feed.revision)!!)
      assertEquals(expected, sources.shown())
    }
  }

  for (written in listOf(true, false)) {
    test("a write held by its row's key stays with it in a whole new value, written: $written") {
      val sources = RcDataSources()
      sources.apply(feed.snapshot())
      if (written) sources.wrote(".rows[0].n", 5)
      val five = RcDataScalar.Integer(5)
      val by = rcDataPath(".rows[id=a].n")
      val hold = sources.hold("rows", rcDataPath(".rows[0].n"), five, by)!!
      assertEquals(rows(row("a", 5), row("b", 2)), sources.shown())
      sources.apply(feed.changed(RcDataChange.Move(at("a"))).snapshot())
      assertEquals(rows(row("b", 2), row("a", 5)), sources.shown())
      hold.release()
      assertEquals(rows(row("b", 2), row("a", 1)), sources.shown())
    }
  }

  test("a held write stays over updates, and goes back to them") {
    val sources = RcDataSources()
    sources.apply(feed.snapshot())
    sources.wrote(".rows[id=a].n", 5)
    val hold = sources.hold("rows", rcDataPath(".rows[id=a].n"), RcDataScalar.Integer(5))!!
    val change = RcDataChange.Set(rcDataPath(".rows[id=a].n"), eight)
    sources.apply(feed.changed(change).since(feed.revision)!!)
    assertEquals(rows(row("a", 5), row("b", 2)), sources.shown())
    hold.release()
    assertEquals(rows(row("a", 8), row("b", 2)), sources.shown())
  }
}
