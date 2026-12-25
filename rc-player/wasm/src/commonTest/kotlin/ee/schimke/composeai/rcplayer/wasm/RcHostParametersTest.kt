package ee.schimke.composeai.rcplayer.wasm

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertNull

val RcHostParametersTest by testSuite {
  test("density accepts positive decimals") {
    assertEquals(2.625f, parseDensityParameter("2.625"))
    assertEquals(2f, parseDensityParameter("2"))
    assertEquals(0.5f, parseDensityParameter(".5"))
    assertEquals(1f, parseDensityParameter(" 1 "))
    assertEquals(15f, parseDensityParameter("1.5e1"))
    assertEquals(MAX_DENSITY_PARAMETER, parseDensityParameter("64"))
  }

  testSuite("density rejects everything else") {
    for (raw in
      listOf(
        null,
        "",
        " ",
        "0",
        "0.0",
        "-2",
        "+2",
        "NaN",
        "Infinity",
        "2.6f",
        "0x1p1",
        "2,625",
        "2.625dp",
        "1e999",
      )) {
      test("\"$raw\"") { assertNull(parseDensityParameter(raw), "density=$raw") }
    }
  }

  test("absent density keeps the platform density") {
    assertEquals(1f, hostDensity(platformDensity = 1f, requested = null))
    assertEquals(2f, hostDensity(platformDensity = 2f, requested = null))
  }

  test("requested density is measured in css pixels") {
    // A 454 px capture at density 2.625 is 172.95 dp wide. Shown in a 454 CSS px box, each dp must
    // span 2.625 CSS px: 2.625 device px at devicePixelRatio 1, 5.25 at devicePixelRatio 2.
    assertEquals(2.625f, hostDensity(platformDensity = 1f, requested = 2.625f))
    assertEquals(5.25f, hostDensity(platformDensity = 2f, requested = 2.625f))
  }

  testSuite("a density past the ceiling is ignored") {

    // Finite, but large enough that dp values times it overflow layout downstream.
    for (raw in listOf("64.01", "1.5e3", "1e37", "3e38")) {
      test("$raw") {
        assertNull(parseDensityParameter(raw), "density=$raw")
      }
    }
  }

  test("a density that overflows when scaled falls back to the platform density") {
    // 3e38 parses as a finite float, but × devicePixelRatio 2 overflows to infinity.
    assertEquals(2f, hostDensity(platformDensity = 2f, requested = 3e38f))
  }

  test("valid language tags pass through") {
    assertEquals(listOf("en-US", "de"), usableLanguageTags(listOf("en-US", "de"), ::isValid))
  }

  test("posix decorations are stripped") {
    assertEquals(
      listOf("en-US", "de-DE", "fr-FR"),
      usableLanguageTags(listOf("en-US@posix", "de_DE.UTF-8", "fr_FR.UTF-8@euro"), ::isValid),
    )
  }

  test("falls back to the primary subtag") {
    assertEquals(listOf("en"), usableLanguageTags(listOf("en-!!"), ::isValid))
  }

  test("duplicates collapse in order") {
    assertEquals(
      listOf("en-US", "en"),
      usableLanguageTags(listOf("en-US", "en-US@posix", "en", "en_US"), ::isValid),
    )
  }

  test("never empty") {
    assertEquals(listOf(FALLBACK_LANGUAGE_TAG), usableLanguageTags(emptyList(), ::isValid))
    assertEquals(listOf(FALLBACK_LANGUAGE_TAG), usableLanguageTags(listOf("", "@", "1"), ::isValid))
  }

  test("a boolean is the boolean value the iOS controller writes") {
    assertEquals(RcNamedValue.BooleanValue(true), parseNamedValue("bool", "true"))
    assertEquals(RcNamedValue.BooleanValue(false), parseNamedValue("bool", "false"))
    // The documented embed contract: a boolean does not validate, anything but `true` is false.
    for (value in listOf("1", "TRUE", "yes", "")) {
      assertEquals(RcNamedValue.BooleanValue(false), parseNamedValue("bool", value), value)
    }
  }

  test("a boolean still reaches the document as the integer1 or0") {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:enabled")),
      )
    fun applied(value: String): Int? {
      val namedValue = parseNamedValue("bool", value)!!
      return RcPlayerState(document, namedValues = mapOf("USER:enabled" to namedValue)).integer(50)
    }
    assertEquals(1, applied("true"))
    assertEquals(0, applied("false"))
  }

  test("every other kind parses as before") {
    assertEquals(RcNamedValue.Text("Ready"), parseNamedValue("string", "Ready"))
    assertEquals(RcNamedValue.FloatValue(0.75f), parseNamedValue("float", "0.75"))
    assertEquals(RcNamedValue.FloatValue(12f), parseNamedValue("dp", "12"))
    assertEquals(RcNamedValue.Integer(7), parseNamedValue("int", "7"))
    assertEquals(
      RcNamedValue.LongValue(1_700_000_000_000),
      parseNamedValue("long", "1700000000000"),
    )
    assertNull(parseNamedValue("int", "seven"))
    assertNull(parseNamedValue("long", "soon"))
    assertNull(parseNamedValue("unknown", "1"))
  }

  test("a six digit color is opaque") {
    assertEquals(0xFFFF8800.toInt(), parseArgbColor("#FF8800"))
    assertEquals(0xFFFF8800.toInt(), parseArgbColor("FF8800"))
    assertEquals(0xFF336699.toInt(), parseArgbColor("#336699"))
    // Surrounding whitespace is trimmed, as the web player's HostApi.parseColor trims it.
    assertEquals(0xFFFF8800.toInt(), parseArgbColor(" #FF8800\n"))
    assertEquals(RcNamedValue.Color(0xFFFF8800.toInt()), parseNamedValue("color", "#FF8800"))
  }

  test("an eight digit color keeps its alpha") {
    assertEquals(0xFFFF8800.toInt(), parseArgbColor("#FFFF8800"))
    assertEquals(0x80FF8800.toInt(), parseArgbColor("80ff8800"))
    assertEquals(0x00FF8800, parseArgbColor("#00FF8800"))
  }

  test("an eight digit color is alpha first not css") {
    // RC_PLAYER_EMBED.md's example: CSS would read "#FF880080" as half-transparent orange.
    assertEquals(0xFF880080.toInt(), parseArgbColor("#FF880080"))
    assertEquals(0x80FF8800.toInt(), parseArgbColor("#80FF8800"))
  }

  testSuite("any other color spelling is dropped") {
    for (value in
      listOf("", "#", "F80", "#FF880", "#FF88001", "#FFFF88001", "+FF8800", "#GG8800", "orange")) {
      test("\"$value\"") {
        assertNull(parseArgbColor(value), value)
        assertNull(parseNamedValue("color", value), value)
      }
    }
  }

  test("a number color is the argb itself") {
    // What JavaScript's String() writes for 0xFFFF8800, its signed form, and 0xFF8800.
    assertEquals(0xFFFF8800.toInt(), argbFromNumber("4294936576"))
    assertEquals(0xFFFF8800.toInt(), argbFromNumber("-30720"))
    assertEquals(0x00FF8800, argbFromNumber("16746496"))
    assertEquals(0xFFFF8800.toInt(), argbFromNumber("4294936576.9"))
    assertEquals(
      RcNamedValue.Color(0xFFFF8800.toInt()),
      parseNamedValue("color", "4294936576", isNumber = true),
    )
  }

  test("a number color is not read as hex digits") {
    // As a string, "16746496" is eight hex digits; as a number it is 0x00FF8800.
    assertEquals(
      0x16746496,
      parseNamedValue("color", "16746496").let { (it as RcNamedValue.Color).argb },
    )
    assertEquals(
      0x00FF8800,
      (parseNamedValue("color", "16746496", isNumber = true) as RcNamedValue.Color).argb,
    )
  }

  test("a number color at the edges of thirty two bits is kept") {
    assertEquals(Int.MIN_VALUE, argbFromNumber("-2147483648"))
    assertEquals(-1, argbFromNumber("4294967295"))
    assertEquals(Int.MIN_VALUE, argbFromNumber("-2147483648.5"))
  }

  testSuite("a number color outside thirty two bits wraps as JavaScript's to int32") {

    // HostApi.parseColor's `v | 0`; each expected value is what Node prints for `v | 0`.
    for ((value, argb) in
      listOf(
        "8589934591" to -1, // 0x1FFFFFFFF
        "4294967296" to 0,
        "-2147483649" to Int.MAX_VALUE,
        "1e+21" to -559939584,
        "-1e+21" to 559939584,
        "1.7976931348623157e+308" to 0,
        "9007199254740994" to 2,
        "-0.5" to 0,
      )) {
      test("$value") {
        assertEquals(argb, argbFromNumber(value), value)
        assertEquals(
          RcNamedValue.Color(argb),
          parseNamedValue("color", value, isNumber = true),
          value,
        )
      }
    }
  }

  testSuite("a number color that is not finite is dropped") {

    // HostApi.parseColor falls through to the hex pattern for these, which they never match.
    for (value in listOf("NaN", "Infinity", "-Infinity", "")) {
      test("\"$value\"") {
        assertNull(argbFromNumber(value), value)
        assertNull(parseNamedValue("color", value, isNumber = true), value)
      }
    }
  }

  test("a color is trimmed as JavaScript trims it") {
    // String.prototype.trim: a byte order mark and the Unicode space separators are trimmed.
    for (value in
      listOf(
        "\uFEFF#FF8800",
        "\u3000#FF8800\u2029",
        "\u00A0\u1680\u2000\u200A\u202F\u205F\u000B\u000C#FF8800\t\r\n",
      )) {
      assertEquals(0xFFFF8800.toInt(), parseArgbColor(value), value)
      assertEquals(RcNamedValue.Color(0xFFFF8800.toInt()), parseNamedValue("color", value), value)
    }
    // ...but the information separators U+001C-U+001F, U+0085 and U+180E are not, so the value
    // does not match and is dropped, as the web player drops it. (U+0085 and U+180E were dropped
    // before this change too; they guard against a regression, not the fix.)
    for (value in listOf("\u001C#FF8800", "#FF8800\u001F", "\u0085#FF8800", "\u180E#FF8800")) {
      assertNull(parseArgbColor(value), value)
      assertNull(parseNamedValue("color", value), value)
    }
  }

  testSuite("only color reads a number differently") {
    for ((typeName, value) in
      listOf(
        "string" to "7",
        "float" to "0.75",
        "dp" to "12",
        "int" to "7",
        "bool" to "true",
        "long" to "17",
      )) {
      test(typeName) {
        assertEquals(
          parseNamedValue(typeName, value),
          parseNamedValue(typeName, value, isNumber = true),
          typeName,
        )
      }
    }
  }
}

private val bcp47 = Regex("[a-zA-Z]{2,8}(-[a-zA-Z0-9]{1,8})*")

private fun isValid(tag: String) = bcp47.matches(tag)
