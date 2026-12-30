package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.layout.drawExtension
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlinx.coroutines.runBlocking

// A drawing Remote Compose doesn't have: a sparkline, as one operation of our own.
// ./gradlew :rc-feature-samples:run -Psample=VendorDrawing

// 1. The operation, and how it is written to a document's bytes and read back.

private data class DrawSparkline(val values: List<Float>) : RcExtensionOperation {
  override val extensionId = Sparklines.id
  override val opcode = SparklineCodec.spec.opcode
  override val codec = SparklineCodec
}

private object SparklineCodec : RcOperationCodec<DrawSparkline> {
  // AndroidX gives each vendor an id. This one is made up.
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5B, 1), "DrawSparkline")

  override fun encode(output: RcWireWriter, value: DrawSparkline) {
    output.writeInt(value.values.size)
    value.values.forEach { output.writeFloatWord(RcFloatWord.literal(it)) }
  }

  override fun decode(input: RcWireReader) =
    DrawSparkline(
      List(input.readCount("values", maximum = 1000)) { input.readFloatWord("value").value },
    )
}

private object Sparklines : RcWireExtension {
  override val id = "com.example.sparklines"
  override val codecs = listOf(SparklineCodec)
}

// 2. Creating a document with it.

private fun RemoteDrawScope.drawSparkline(values: List<Float>, paint: RemotePaint) {
  drawExtension(paint) { DrawSparkline(values) }
}

private suspend fun stepsDocument(steps: List<Float>): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 160, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
      RemoteText("Steps this week".rs)
      RemoteCanvas(RemoteModifier.fillMaxWidth().height(80.rdp)) {
        drawSparkline(steps, RemotePaint { color = Color(0xFF6750A4).rc })
      }
    }
  }

// 3. Playing it: the player calls draw() where the document has the operation.

private object SparklinePlayer : RcPlayerExtension {
  override val wire = Sparklines

  override fun createSession(document: RcDocument, state: RcPlayerState) =
    object : RcExtensionSession {
      override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
        val values = (operation as DrawSparkline).values
        val (width, height) = scope.size
        val line = Path()
        values.forEachIndexed { i, value ->
          val x = width * i / (values.size - 1)
          val y = height * (1 - value / values.max())
          if (i == 0) line.moveTo(x, y) else line.lineTo(x, y)
        }
        val stroke = Stroke(width / 60, cap = StrokeCap.Round, join = StrokeJoin.Round)
        scope.drawScope.drawPath(line, Color(scope.paintColor), style = stroke)
      }
    }
}

@Composable
fun VendorDrawing() {
  val document = remember {
    runBlocking { stepsDocument(listOf(4200f, 6100f, 5300f, 9800f, 7400f, 11200f, 8600f)) }
  }
  val extensions = remember { RcPlayerExtensions(SparklinePlayer) }
  RcComposePlayer(document, extensions, Modifier.fillMaxSize())
}

fun main() = singleWindowApplication(title = "A vendor's drawing") { VendorDrawing() }
