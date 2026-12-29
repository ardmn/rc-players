package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import kotlin.test.assertEquals

private val End = RcNoArg(RcOpcodes.CONTAINER_END)

/** A list of talks with the speakers of each, and the first talk's title on its own. */
private val use =
  RcDocument(
      testHeader,
      listOf(
        RcDataSource(50, "agenda", "json", byteArrayOf()),
        RcDataRef(51, 50, rcDataPath(".talks")),
        RcDataValue(40, 51, RcDataType.Count, "0"),
        RcDataRef(52, 51, rcDataPath("[0].title")),
        RcDataValue(41, 52, RcDataType.Text, ""),
        RcDataForEach(53, RcDataForEach.NoIndex, 51, rcDataPath(".id")),
        RcDataRef(54, 53, rcDataPath(".title")),
        RcDataValue(42, 54, RcDataType.Presence, ""),
        RcDataRef(55, 53, rcDataPath(".speakers")),
        RcDataForEach(56, RcDataForEach.NoIndex, 55, emptyList()),
        RcDataRef(57, 56, rcDataPath(".name")),
        RcDataValue(43, 57, RcDataType.Text, ""),
        End,
        RcDataRef(58, 53, rcDataPath(".star")),
        RcDataWrite(58, RcDataType.Boolean, 40),
        RcDataHostAction("open", 53),
        End,
        RcDataHostAction("open", 50),
        RcDataValue(44, 99, RcDataType.Text, ""),
      ),
    )
    .rcDataUse()

private fun <T> Map<RcDataPlace, T>.byName() = mapKeys { it.key.toString() }

val RcDataUseTest by testSuite {
  test("the sources a document declares") {
    assertEquals(listOf("agenda" to "json"), use.sources.map { it.name to it.format })
  }

  test("what is read, whichever element of a list it is in, and as what") {
    assertEquals(
      mapOf(
        "agenda.talks" to setOf(RcDataType.Count),
        "agenda.talks[].title" to setOf(RcDataType.Text, RcDataType.Presence),
        "agenda.talks[].speakers[].name" to setOf(RcDataType.Text),
      ),
      use.reads.byName(),
    )
  }

  test("the lists that are repeated, and their keys") {
    assertEquals(
      mapOf(
        "agenda.talks" to setOf<RcDataStep>(RcDataStep.Field("id")),
        "agenda.talks[].speakers" to emptySet(),
      ),
      use.lists.byName(),
    )
  }

  test("what is written, and what the host's actions are given") {
    assertEquals(mapOf("agenda.talks[].star" to setOf(RcDataType.Boolean)), use.writes.byName())
    assertEquals(
      mapOf("open" to listOf("agenda.talks[]", "agenda")),
      use.actions.mapValues { (_, places) -> places.map { it.toString() } },
    )
  }

  test("a part that nothing declares") { assertEquals(setOf(99), use.undeclared) }
}
