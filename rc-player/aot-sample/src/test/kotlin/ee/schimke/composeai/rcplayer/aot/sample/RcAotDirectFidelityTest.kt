package ee.schimke.composeai.rcplayer.aot.sample

import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import kotlin.test.assertTrue

/**
 * Every document the direct compiler accepted draws what the player draws: under 1% of its pixels
 * differ by more than a rounding error. The direct compiler re-implements the player's semantics
 * for the operations it accepts, so this is what keeps the two from drifting apart.
 */
val RcAotDirectFidelityTest by testSuite {
  test("direct documents draw what the player draws") {
    val results = RcAotCompare.compare(corpus, names, out = null)
    assertTrue(results.isNotEmpty(), "the direct compiler accepted none of the sample documents")
    val drifted = results.filter { it.differing >= 1.0 }
    assertTrue(drifted.isEmpty(), "drawn differently from the player: $drifted")
  }

  test("a click changes what the direct checkbox draws as the player does") {
    val name = names.first { it.startsWith("checkboxbutton") }
    val click = RcAotCompare.click(corpus, name)
    assertTrue(click.directChanged >= 1.0, "a click left the direct checkbox unchanged: $click")
    assertTrue(click.afterClick < 1.0, "after a click the direct checkbox differs: $click")
  }
}

private val corpus = File(System.getProperty("rc.aot.corpus"))

private val names = System.getProperty("rc.aot.documents").split(',')
