@file:OptIn(
  ExperimentalRcLiveMedia::class,
  ExperimentalRcLocalisedText::class,
  ExperimentalRcPartVisibility::class,
  ExperimentalRcTimeSeries::class,
  ExperimentalRcWireExtension::class,
)

package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeRead
import ee.schimke.composeai.rctimeseries.RcTimeScale
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeValue
import ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility
import ee.schimke.composeai.rcvisibility.RcReportVisibility
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertTrue

private fun extended(vararg operations: RcOperation): ByteArray =
  RcDocumentCodec.encode(
    RcDocument(decode("", document()).header, operations.toList()),
    RcWireExtensions(LOWERED),
  )

private val DURATION = RcDuration(42, RcFloatWord.literal(5_400f), RcTextWidth.Short, maxUnits = 2)

/** The latest reading of the series "power". */
private val POWER_OPERATIONS =
  arrayOf<RcOperation>(
    RcTimeSeries(43, "power", 0, false, RcTimePoints.Empty),
    RcTimeScale(44, listOf(43), 0, RcTimeEnd.Latest, null, null, false),
    RcTimeValue(45, 44, 43, RcFloatWord.literal(1f), RcTimeRead.Value),
  )
private val POWER = extended(*POWER_OPERATIONS)

/** A macro with [body], and a call of it. */
private fun inMacro(vararg body: RcOperation): Array<RcOperation> {
  val extensions = RcWireExtensions(LOWERED)
  val output = RcWireWriter()
  body.forEach { RcDocumentCodec.encodeOperation(output, it, extensions) }
  return arrayOf(
    RcMacroDefine(90, emptyList(), output.toByteArray()),
    RcMacroCall(90, emptyList()),
    RcNoArg(RcOpcodes.CONTAINER_END),
  )
}

val LowerTest by testSuite {
  for (edits in listOf("lower", "appwidget36", "lower,optimize")) {
    test("$edits writes the operations of extensions with ordinary ones") {
      val document =
        extended(
          DURATION,
          RcTextData(46, "camera.door"),
          RcIntegerConstant(47, 1),
          RcMediaSource(48, 46, 47),
          RcReportVisibility("price", null, 1f, 0),
        )
      val ran = tool("rcedit", edits, input = document)
      assertEquals(0, ran.status, ran.error)
      // Read by the decoder that knows no vendor's operations.
      assertTrue(shown(ran.bytes).none { "0x5953" in it })
      assertContains(ran.error, "nothing plays unless the app sets \"media/camera.door/picture\"")
      assertContains(ran.error, "isn't told when the part \"price\" is visible")
    }
  }

  test("a text is what the extension makes of it in English") {
    val ran = tool("rcedit", "lower", input = extended(DURATION))
    assertEquals(0, ran.status, ran.error)
    assertEquals(listOf("1 hr, 30 min"), texts(ran.bytes))
  }

  test("what is only in a macro's body is lowered as well") {
    val ran = tool("rcedit", "lower", input = extended(*inMacro(DURATION)))
    assertEquals(0, ran.status, ran.error)
    val macro =
      RcDocumentCodec.decode(ran.bytes).operations.filterIsInstance<RcMacroDefine>().single()
    // Read by the decoder that knows no vendor's operations.
    val body = RcDocumentCodec.decodeOperations(macro.body)
    assertEquals(listOf(RcTextData(42, "1 hr, 30 min")), body)
  }

  test("the readings of a graph in a macro's body are read from a file") {
    val graph = extended(*inMacro(*POWER_OPERATIONS))
    val files = mapOf("power.csv" to "0,17.5".encodeToByteArray())
    val ran = tool("rcedit", "-r", "power=power.csv", "lower", input = graph, files = files)
    assertEquals(0, ran.status, ran.error)
  }

  test("the readings of a graph are read from a file, in any order") {
    val readings = "2026-12-28T14:00:00Z,17.5\n\n1766930400000 12\n"
    val ran =
      tool(
        *arrayOf("rcedit", "-r", "power=power.csv", "lower"),
        input = POWER,
        files = mapOf("power.csv" to readings.encodeToByteArray()),
      )
    assertEquals(0, ran.status, ran.error)
    assertContains(shown(ran.bytes), "FloatConstant id=45 value=17.5")
  }

  test("a graph without readings is empty, and that is said") {
    assertContains(tool("rcedit", "lower", input = POWER).error, "no readings for power, which -r")
  }

  for ((what, option, message) in
    listOf(
      Triple("a series that isn't there", "sun=power.csv", "the document has no series sun"),
      Triple("what is no reading", "power=bad.csv", "power:2: a reading is a time and a number"),
    )) {
    test("$what is refused") {
      val files =
        mapOf("power.csv" to "0,1", "bad.csv" to "0,1\nnoon,2").mapValues {
          it.value.encodeToByteArray()
        }
      val ran = tool("rcedit", "-r", option, "lower", input = POWER, files = files)
      assertTrue(ran.status != 0)
      assertContains(ran.error, message)
    }
  }
}
