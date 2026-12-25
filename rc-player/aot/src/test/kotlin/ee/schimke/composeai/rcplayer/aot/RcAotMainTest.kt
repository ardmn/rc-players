package ee.schimke.composeai.rcplayer.aot

import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

val RcAotMainTest by testSuite {
  test("internal visibility rewrites top level declarations only") {
    val source =
      """
      public object CardRcDocument {
        public const val WIDTH: Int = 1
      }

      @Composable
      public fun CardRc(modifier: Modifier = Modifier) {
        val text = "public fun"
      }
      """
        .trimIndent()
    val internal = RcAotMain.withVisibility(source, "internal")
    assertTrue(internal.contains("internal object CardRcDocument {"))
    assertTrue(internal.contains("internal fun CardRc("))
    assertTrue(internal.contains("  public const val WIDTH: Int = 1"))
    assertTrue(internal.contains("\"public fun\""))
    assertEquals(source, RcAotMain.withVisibility(source, "public"))
  }

  test("a strict refusal names every document and the way out") {
    val message =
      RcAotMain.refusalMessage(
        linkedMapOf("a.rc" to "layout Image", "b.rc" to "modifier graphics layer"),
      )
    assertTrue(message.contains("2 document(s) cannot be compiled straight to Compose"))
    assertTrue(message.contains("  a.rc: layout Image"))
    assertTrue(message.contains("  b.rc: modifier graphics layer"))
    assertTrue(message.contains("mode = \"player\""))
  }

  test("two documents that generate one file are refused") {
    val corpus =
      generateSequence(File("").absoluteFile) { it.parentFile }
        .map { it.resolve("scripts/rc-catalog-corpus/corpus") }
        .first { it.isDirectory }
    val document = corpus.resolve("button-filled__ideal__default__compact.rc")
    val root = createTempDirectory().toFile()
    val dark = root.resolve("dark").apply { mkdirs() }
    document.copyTo(dark.resolve(document.name))
    val out = root.resolve("out")
    val failure =
      assertFailsWith<IllegalStateException> {
        RcAotMain.main(
          arrayOf("--package=p", "--out=$out", document.path, dark.resolve(document.name).path),
        )
      }
    assertTrue(failure.message!!.contains("as an earlier document does"))
  }
}
