package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.desktop.renderRcPicture
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeParseException
import kotlin.system.exitProcess

internal val RCRENDER =
  Tool(
    "rcrender",
    "rsvg-convert",
    "draw a document as a PNG image",
    """
    usage: rcrender [-dl] [-s SCALE] [-g WIDTHxHEIGHT] [-a SECONDS] [-t TIME] [FILE] > IMAGE
           rcrender [-dl] [-s SCALE] [-g WIDTHxHEIGHT] [-a SECONDS] [-t TIME] -C DIRECTORY FILE…
           rcrender [-dl] [-g WIDTHxHEIGHT] -i IMAGE FILE

      -d  as in the dark theme                  -a  after its animations ran that long (0)
      -s  this many times its size (1)          -g  in this many pixels, before -s, and not the
      -l  local: fetch no fonts or images           size in its header
      -t  as at this time, 10:09 or 2026-12-27T10:09:30, and not now
      -C  write card.png there for each card.rc
      -i  keep playing, and replace IMAGE with a new one each time one is asked for

    A version of a recording is session.rcrec@2.5, what was shown after 2.5 seconds.

      rcsed 's/"Hello/"Bonjour/' card.rc | rcrender -s 2 > bonjour.png

    It draws with the desktop player, so an Android player can differ. Text that names no font is in
    Roboto Flex, close to a phone's Roboto; serif and monospace are this computer's own.
    What the player cannot draw is reported, and the status is 1 if that is all of a document.

    With -i, standard input takes JSON lines: request_frame, resize, mouse_event, key_event,
    set_variable, set_theme and shutdown, as in `rcli stream`. See README.md.
    """,
  ) { args ->
    val options = Options.parse("dls:g:a:t:C:i:", args)
    val scale = options.number('s', 1.0)
    if (scale <= 0 || scale > 16) fail("-s takes a scale, up to 16")
    val seconds = options.number('a', 0.0)
    if (seconds < 0 || seconds > 600) fail("-a takes seconds, up to 600")
    val size =
      options['g']?.let {
        val (width, height) =
          SIZE.matchEntire(it)?.destructured ?: fail("-g takes WIDTHxHEIGHT, such as 400x200")
        width.toInt() to height.toInt()
      }
    val at = options['t']?.let(::epochMillis)
    val directory = options['C']
    val paths = options.operands.ifEmpty { listOf("-") }
    options['i']?.let { image ->
      for (other in "satC") if (other in options) fail("-i goes without -$other")
      val path = paths.singleOrNull() ?: fail("-i plays one file")
      if (path == "-") fail("-i reads messages from standard input, so name a file")
      return@Tool renderLive(version(path), image, size, 'd' in options, 'l' !in options)
    }
    if (directory == null && paths.size > 1) fail("one file at a time, or -C for a directory")
    val images = paths.map(::imageName)
    images
      .groupingBy { it }
      .eachCount()
      .filterValues { it > 1 }
      .keys
      .firstOrNull()
      ?.let { fail("more than one of them would be $it") }
    if (directory == null && terminal) fail("not writing an image to a terminal: redirect it")

    var status = 0
    for ((path, image) in paths.zip(images)) {
      val picture =
        renderRcPicture(
          version(path),
          size?.first,
          size?.second,
          scale.toFloat(),
          dark = 'd' in options,
          seconds = seconds.toFloat(),
          epochMillis = at,
          network = 'l' !in options,
        )
      for (problem in picture.problems) error("$path: $problem\n")
      val png = picture.png
      when {
        png == null -> status = 1
        directory == null -> write(png)
        else -> writeFile("$directory/$image", png)
      }
    }
    status
  }

private fun imageName(path: String): String {
  val name = path.substringAfterLast('/').removeSuffix(".rc")
  return "${if (name == "-") "standard-input" else name}.png"
}

private val SIZE = Regex("""([1-9]\d{0,4})x([1-9]\d{0,4})""")

/** The time of day today, or a date and a time, here. */
private fun epochMillis(text: String): Long {
  val local =
    try {
      if ('T' in text) LocalDateTime.parse(text) else LocalDate.now().atTime(LocalTime.parse(text))
    } catch (_: DateTimeParseException) {
      fail("-t takes 10:09 or 2026-12-27T10:09:30, not $text")
    }
  return local.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
}

/** Its own program: it needs a JVM, for Compose, which the others do not. */
internal object RcRender {
  @JvmStatic
  fun main(args: Array<String>) {
    // Drawing needs no display, and asking for one fails where there is none.
    System.setProperty("java.awt.headless", "true")
    exitProcess(run("rcrender", args.toList(), SystemIo, listOf(RCRENDER)))
  }
}
