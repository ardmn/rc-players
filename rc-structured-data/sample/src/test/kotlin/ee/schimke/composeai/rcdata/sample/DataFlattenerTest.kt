package ee.schimke.composeai.rcdata.sample

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcStreamFlattener
import ee.schimke.composeai.rcdata.RcDataRef
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.creation.RcDataFeeds
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import java.lang.ref.WeakReference
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** What a host's flattener for the data makes of documents that declare a source without a feed. */
@OptIn(ExperimentalRcCreationApi::class)
val DataFlattenerTest by testSuite {
  test("another vendor's operation without a codec of its own stays in the document") {
    val flattener =
      RcDataFeeds(emptyList()).createFlattener(RcWireExtensions(RcStructuredData, OtherExtension))
    assertContains(flattener.operations(initial("A"), OtherOperation(7)), OtherOperation(7))
  }

  test("what a source started with is let go once the document starts with something else") {
    val flattener = RcDataFeeds(emptyList()).createFlattener(RcWireExtensions(RcStructuredData))
    val first = flattener.showsAndForgets("A")
    assertEquals("B", flattener.title(initial("B")))
    repeat(50) {
      if (first.get() != null) {
        System.gc()
        Thread.sleep(20)
      }
    }
    assertNull(first.get())
    assertEquals("B", flattener.title(initial("B")))
  }
}

private val HEADER = RcHeader(RcVersion(1, 2, 0), legacyWidth = 100, legacyHeight = 100)

private fun initial(title: String) = """{"title":"$title"}""".encodeToByteArray()

@OptIn(ExperimentalRcCreationApi::class)
private fun RcStreamFlattener.operations(
  initial: ByteArray,
  vararg others: RcOperation,
): List<RcOperation> {
  val data =
    listOf(
      RcDataSource(50, "talk", "json", initial),
      RcDataRef(51, 50, rcDataPath(".title")),
      RcDataValue(45, 51, RcDataType.Text, "untitled"),
    )
  return flatten(RcDocument(HEADER, data + others)) { it }.document.operations
}

@OptIn(ExperimentalRcCreationApi::class)
private fun RcStreamFlattener.title(initial: ByteArray): String =
  operations(initial).filterIsInstance<RcTextData>().single { it.id == 45 }.text

/** Shows [title], leaving nothing here that holds what the document started with. */
@OptIn(ExperimentalRcCreationApi::class)
private fun RcStreamFlattener.showsAndForgets(title: String): WeakReference<ByteArray> {
  val initial = initial(title)
  assertEquals(title, title(initial))
  return WeakReference(initial)
}

private data class OtherOperation(val value: Int) : RcExtensionOperation {
  override val extensionId
    get() = OtherExtension.id

  override val opcode
    get() = OtherCodec.spec.opcode
}

private object OtherCodec : RcOperationCodec<OtherOperation> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5A, 9), "Other")

  override fun decode(input: RcWireReader) = OtherOperation(input.readInt("value"))

  override fun encode(output: RcWireWriter, value: OtherOperation) = output.writeInt(value.value)
}

private object OtherExtension : RcWireExtension {
  override val id = "com.example.other"
  override val codecs = listOf(OtherCodec)
}
