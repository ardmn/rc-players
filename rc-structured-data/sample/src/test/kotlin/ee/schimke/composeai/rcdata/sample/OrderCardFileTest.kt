package ee.schimke.composeai.rcdata.sample

import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import kotlin.test.assertContentEquals

/**
 * `order-card.rc`, the card over JSON, for what reads documents and does not make them, such as
 * `rc-tools/demos/flatten.sh`. `-Prc.structured.data.update=true` writes it again.
 */
val OrderCardFileTest by testSuite {
  test("order-card.rc is the card the sample makes") {
    val file = File("order-card.rc")
    val made = orderCardDocument(OrderFormats.first { it.format.id == "json" })
    if (System.getProperty("rc.structured.data.update") == "true") file.writeBytes(made)
    assertContentEquals(made, file.readBytes())
  }
}
