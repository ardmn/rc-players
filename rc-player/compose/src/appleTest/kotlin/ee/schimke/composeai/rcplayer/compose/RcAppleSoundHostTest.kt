package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite

val RcAppleSoundHostTest by testSuite {
  test("missing resources and repeated disposal need no audio device") {
    val host = RcAppleSoundHost()

    host.playSound(404)
    host.loadSound(7, byteArrayOf())
    host.dispose()
    host.dispose()
    host.playSound(7)
  }
}
