package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** The player's half: what each operation does. A host installs it in `LocalRcPlayerExtensions`. */
@OptIn(ExperimentalRcPlayerApi::class)
object AcmePlayerExtension : RcPlayerExtension {
  override val wire = AcmeExtension

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    AcmeSession
}

@OptIn(ExperimentalRcPlayerApi::class)
private object AcmeSession : RcExtensionSession {
  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    if (operation is RcInitials) {
      val text = values.state.text(operation.textId).orEmpty()
      val initials = text.split(' ').mapNotNull { it.firstOrNull()?.uppercase() }
      values.setText(operation.outId, initials.joinToString(""))
    }
  }

  override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
    if (operation is RcCycle) {
      val next = (values.state.float(operation.valueId) ?: 0f) + operation.step
      values.setFloat(operation.valueId, if (next > operation.last) 0f else next)
    }
  }

  override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
    if (operation !is RcDrawStar) return
    val size = scope.size
    val star = star(operation.points, size)
    val color = Color(scope.paintColor)
    with(scope.drawScope) {
      clipRect(right = size.width * scope.state.resolve(operation.filled)) {
        drawPath(star, color)
      }
      drawPath(star, color, style = Stroke(size.width / 36))
    }
  }

  private fun star(points: Int, size: Size): Path =
    Path().apply {
      val outer = min(size.width, size.height) / 2 * 0.95f
      repeat(points * 2) { i ->
        val radius = if (i % 2 == 0) outer else outer * 0.45f
        val angle = PI * i / points - PI / 2
        val x = size.width / 2 + radius * cos(angle).toFloat()
        val y = size.height / 2 + radius * sin(angle).toFloat()
        if (i == 0) moveTo(x, y) else lineTo(x, y)
      }
      close()
    }
}
