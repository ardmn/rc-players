package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import java.io.RandomAccessFile
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * The vendored `fonts.json` must describe the files beside it, exactly.
 *
 * This lane is **manifest-only** — it never fetches — so a family the manifest does not declare is
 * a family the CMP and Wasm players cannot draw, and the document renders in a fallback face rather
 * than failing. That makes the gap invisible to a raster comparison, and it is how `google:Inter`
 * went missing while seven other branded families were present: four `remote-m3` typeface themes
 * name it, and only `composeSupportReport` said so — `CoreText[21]: custom font family google:Inter
 * (47) has no DataFont`. Adding it took those four documents from 3.01/3.00/2.64/2.02% against the
 * reference bake to 1.79/1.79/1.45/1.39%.
 *
 * Two invariants, and the second is the one with teeth.
 *
 * **Every declared file exists.** A manifest naming a file that was never committed fails the same
 * way as a missing family, one step later.
 *
 * **Every declared weight matches the file's own `OS/2.usWeightClass`.** The Google Fonts CSS2
 * endpoint returns its `@font-face` blocks in **descending** weight, so the first URL for
 * `wght@400;700` is the *700*. Naming the downloads in the order they appear silently swaps the
 * pair — which is what happened while adding Inter here, and a 400/700 swap is not something a
 * reviewer catches by eye in a render. Reading the weight out of the file is the check that does. A
 * variable file is listed once per weight it covers, so for one the check is that the declared
 * weight lies inside its `fvar` `wght` range instead.
 */
val RcVendoredFontManifestTest by testSuite {
  test("every declared face is committed beside the manifest") {
    val missing =
      families().flatMap { (name, fonts) ->
        fonts.filterNot { (file, _) -> File(fontsDir, file).isFile }.map { "$name -> ${it.first}" }
      }
    assertTrue(
      missing.isEmpty(),
      "the manifest declares faces that are not committed: $missing — this lane never fetches, so " +
        "a missing file is a family that silently draws a fallback",
    )
  }

  testSuite("every declared weight matches the face's own usWeightClass") {
    for ((name, fonts) in families()) {
      test(name) {
        for ((file, declared) in fonts) {
          weightRange(File(fontsDir, file))?.let { range ->
            assertTrue(
              declared.toFloat() in range,
              "$name: $file is declared weight $declared, outside its wght axis $range",
            )
            continue
          }
          val actual = usWeightClass(File(fontsDir, file)) ?: continue
          assertEquals(
            declared,
            actual,
            "$name: $file is declared weight $declared but its OS/2 table says $actual. The CSS2 " +
              "endpoint returns @font-face blocks in DESCENDING weight, so naming downloads in the " +
              "order they arrive swaps the pair",
          )
        }
      }
    }
  }

  test("the branded families the remote-m3 typeface themes name are all present") {
    val names = families().map { it.first }.toSet()
    // `google:Inter` is the one that was missing; the rest guard against a regeneration dropping a
    // family that is still referenced. See the class doc.
    val required =
      listOf("Inter", "Orbitron", "Space Grotesk", "JetBrains Mono", "Google Sans Flex")
    val absent = required.filterNot { it in names }
    assertTrue(absent.isEmpty(), "the vendored manifest no longer declares $absent — got $names")
  }
}

private const val FONTS_DIR = "../../rc-player/wasm/dist-assets/fonts"

private val fontsDir = File(FONTS_DIR)

private fun families(): List<Pair<String, List<Pair<String, Int>>>> {
  val manifest = File(fontsDir, "fonts.json")
  assertTrue(manifest.isFile, "no manifest at ${manifest.absolutePath}")
  // Deliberately parsed with the player's own reader rather than a test-only JSON dependency,
  // matching RcCmpRenderHarness.
  val root = rcParseJson(manifest.readText()) as RcJsonValue.Obj
  val list = (root.entries.getValue("families") as RcJsonValue.Arr).items
  return list.map { entry ->
    val obj = (entry as RcJsonValue.Obj).entries
    val name = (obj.getValue("name") as RcJsonValue.Str).value
    val fonts =
      (obj.getValue("fonts") as RcJsonValue.Arr).items.map { font ->
        val f = (font as RcJsonValue.Obj).entries
        (f.getValue("file") as RcJsonValue.Str).value to
          (f.getValue("weight") as RcJsonValue.Num).value.toInt()
      }
    name to fonts
  }
}

/** `OS/2.usWeightClass`, or null when the file has no `OS/2` table. */
private fun usWeightClass(file: File): Int? =
  RandomAccessFile(file, "r").use { raf ->
    tableOffset(raf, "OS/2")?.let {
      raf.seek(it + 4)
      raf.readUnsignedShort()
    }
  }

/** The `fvar` `wght` axis's `min..max`, or null for a static face or one without that axis. */
private fun weightRange(file: File): ClosedFloatingPointRange<Float>? =
  RandomAccessFile(file, "r").use { raf ->
    val fvar = tableOffset(raf, "fvar") ?: return@use null
    raf.seek(fvar + 4)
    val axesOffset = raf.readUnsignedShort()
    raf.skipBytes(2)
    val axisCount = raf.readUnsignedShort()
    val axisSize = raf.readUnsignedShort()
    (0 until axisCount).firstNotNullOfOrNull { i ->
      raf.seek(fvar + axesOffset + i.toLong() * axisSize)
      val tag = ByteArray(4).also { raf.readFully(it) }.decodeToString()
      val min = raf.readInt() / 65536f
      raf.skipBytes(4)
      val max = raf.readInt() / 65536f
      if (tag == "wght") min..max else null
    }
  }

/** The offset of table [tag] in [raf]'s font, or null when it has none. */
private fun tableOffset(raf: RandomAccessFile, tag: String): Long? {
  raf.seek(4)
  val tables = raf.readUnsignedShort()
  for (i in 0 until tables) {
    raf.seek(12L + 16L * i)
    val name = ByteArray(4).also { raf.readFully(it) }.decodeToString()
    raf.skipBytes(4)
    val offset = raf.readInt().toLong() and 0xffffffffL
    if (name == tag) return offset
  }
  return null
}
