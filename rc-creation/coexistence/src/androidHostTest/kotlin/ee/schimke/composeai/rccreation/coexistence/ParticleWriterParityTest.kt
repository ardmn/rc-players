@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rccreation.coexistence

import de.infix.testBalloon.framework.core.testSuite
import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression as AndroidxExpression
import androidx.compose.remote.creation.RemoteComposeWriter
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import kotlin.test.assertEquals

/**
 * rc-players' writer against AndroidX's `RemoteComposeWriter` (remote-creation-core, the fork's
 * baseline) for the same impulse and particle calls: what follows each one's header is the same,
 * byte for byte, ids included. A plain JVM test: neither writer needs Android (decoding would, for
 * its tracing, so the bytes are compared as they are). The AndroidX writer is given no content
 * description: an empty one is written as a text and takes the first id.
 */
val ParticleWriterParityTest by testSuite {

test("impulse particles loop and comparisons match androidx") {
    val androidxHeader = RemoteComposeWriter(100, 100, null, RcPlatformServices.None).encodeToByteArray().size
    val rcPlayersHeader = RemoteDocumentWriter(100, 100).encodeToByteArray().size
    val androidx = androidx().let { it.copyOfRange(androidxHeader, it.size) }
    val rcPlayers = rcPlayers().let { it.copyOfRange(rcPlayersHeader, it.size) }
    assertEquals(androidx.toHex(), rcPlayers.toHex())
  }

test("the expression operators are androidxs") {
    assertEquals(AndroidxExpression.CMD1.toRawBits(), AnimatedFloatExpression.CMD1.toRawBits())
    assertEquals(AndroidxExpression.CMD2.toRawBits(), AnimatedFloatExpression.CMD2.toRawBits())
    assertEquals(AndroidxExpression.VAR1.toRawBits(), AnimatedFloatExpression.VAR1.toRawBits())
    assertEquals(AndroidxExpression.RAND.toRawBits(), AnimatedFloatExpression.RAND.toRawBits())
  }
}

  private fun ByteArray.toHex(): String =
    joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }



  private fun androidx(): ByteArray {
    val writer = RemoteComposeWriter(100, 100, null, RcPlatformServices.None)
    val variables = FloatArray(2)
    writer.impulse(1.6f, 0.5f) {
      val system =
        writer.createParticles(
          variables,
          arrayOf(
            floatArrayOf(AndroidxExpression.VAR1, 10f, AndroidxExpression.MUL),
            floatArrayOf(AndroidxExpression.RAND),
          ),
          3,
        )
      writer.impulseProcess {
        writer.particlesLoop(
          system,
          floatArrayOf(variables[0], 90f, AndroidxExpression.SUB),
          arrayOf(floatArrayOf(variables[0], 1f, AndroidxExpression.ADD), floatArrayOf(variables[1])),
        ) {
          writer.drawRect(variables[0], 0f, 4f, 4f)
        }
        writer.particlesComparison(
          system,
          0,
          -1f,
          -1f,
          floatArrayOf(variables[0], 50f, AndroidxExpression.SUB),
          arrayOf(floatArrayOf(0f), floatArrayOf(variables[1])),
        ) {
          writer.drawRect(variables[0], 8f, 4f, 12f)
        }
        writer.particlesComparison(
          system,
          0,
          0f,
          3f,
          floatArrayOf(1f),
          arrayOf(
            floatArrayOf(variables[0], AndroidxExpression.CMD2),
            floatArrayOf(variables[1]),
          ),
          arrayOf(
            floatArrayOf(variables[0], AndroidxExpression.CMD1),
            floatArrayOf(variables[1]),
          ),
          null,
        )
      }
    }
    return writer.encodeToByteArray()
  }



  private fun rcPlayers(): ByteArray {
    val writer = RemoteDocumentWriter(100, 100)
    val variables = FloatArray(2)
    writer.impulse(1.6f, 0.5f) {
      val system =
        writer.createParticles(
          variables,
          arrayOf(
            floatArrayOf(AnimatedFloatExpression.VAR1, 10f, AnimatedFloatExpression.MUL),
            floatArrayOf(AnimatedFloatExpression.RAND),
          ),
          3,
        )
      writer.impulseProcess {
        writer.particlesLoop(
          system,
          floatArrayOf(variables[0], 90f, AnimatedFloatExpression.SUB),
          arrayOf(
            floatArrayOf(variables[0], 1f, AnimatedFloatExpression.ADD),
            floatArrayOf(variables[1]),
          ),
        ) {
          writer.drawRect(variables[0], 0f, 4f, 4f)
        }
        writer.particlesComparison(
          system,
          0,
          -1f,
          -1f,
          floatArrayOf(variables[0], 50f, AnimatedFloatExpression.SUB),
          arrayOf(floatArrayOf(0f), floatArrayOf(variables[1])),
        ) {
          writer.drawRect(variables[0], 8f, 4f, 12f)
        }
        writer.particlesComparison(
          system,
          0,
          0f,
          3f,
          floatArrayOf(1f),
          arrayOf(
            floatArrayOf(variables[0], AnimatedFloatExpression.CMD2),
            floatArrayOf(variables[1]),
          ),
          arrayOf(
            floatArrayOf(variables[0], AnimatedFloatExpression.CMD1),
            floatArrayOf(variables[1]),
          ),
          null,
        )
      }
    }
    return writer.encodeToByteArray()
  }


