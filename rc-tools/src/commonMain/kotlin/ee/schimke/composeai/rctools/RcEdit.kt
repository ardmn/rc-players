package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.RcApproximation
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.RcTargetProfile
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.adaptTo
import ee.schimke.composeai.rcplayer.edit.animationTimeAsWallClock
import ee.schimke.composeai.rcplayer.edit.bitmapUrls
import ee.schimke.composeai.rcplayer.edit.collapseConstantStateLayouts
import ee.schimke.composeai.rcplayer.edit.colorThemesAsFallbacks
import ee.schimke.composeai.rcplayer.edit.embedBitmapUrls
import ee.schimke.composeai.rcplayer.edit.embedFonts
import ee.schimke.composeai.rcplayer.edit.flattenGraphicsLayers
import ee.schimke.composeai.rcplayer.edit.fontFamilies
import ee.schimke.composeai.rcplayer.edit.hardcodeDensity
import ee.schimke.composeai.rcplayer.edit.hardcodeUnboundNamedValues
import ee.schimke.composeai.rcplayer.edit.inlineEmbeddedDocuments
import ee.schimke.composeai.rcplayer.edit.innermostClicks
import ee.schimke.composeai.rcplayer.edit.namedVariables
import ee.schimke.composeai.rcplayer.edit.needsDisplay
import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.edit.stripDebugOperations
import ee.schimke.composeai.rcplayer.edit.textOnCircleAsGlyphs
import ee.schimke.composeai.rcplayer.edit.unwrapSingleBranchStateLayouts
import ee.schimke.composeai.rcplayer.edit.unwrapSingleChildBoxes
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.edit.withoutDefaultAnimations
import ee.schimke.composeai.rcplayer.edit.withoutExpressionAnimations
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTheme

/** What the edits of one run share. */
private class Fixing(val display: RcDisplay, val theme: Int) {
  /** What the result shows differently, for the person to know. */
  val notes = ArrayList<String>()
}

/** One standard edit: a rewrite that needs no script. */
private class Edit(
  val name: String,
  val summary: String,
  val apply: Fixing.(RcDocument) -> RcDocument,
)

private val EDITS: List<Edit> =
  listOf(
    Edit("data", "write out the loops and values of structured data, from the files -s names") {
      it
    },
    Edit("lower", "write this project's extensions with ordinary operations, where any can do it") {
      it
    },
    Edit("embed", "put in the files that -e names, which every edit does first") { it },
    Edit("inline", "put embedded documents in place of what loads them") {
      it.inlineEmbeddedDocuments()
    },
    Edit(
      "values",
      "take out the names an app binds, leaving their values, where no app binds them",
    ) { document ->
      // The platform binds its own names (SYSTEM: colors) even in a widget.
      val others = document.namedVariables.map { it.name }.filter { it.startsWith("SYSTEM:") }
      document.hardcodeUnboundNamedValues(others.toSet())
    },
    Edit("states", "keep only the branch a state that cannot change shows") {
      it.collapseConstantStateLayouts().unwrapSingleBranchStateLayouts()
    },
    Edit("boxes", "put the one child of a box that adds nothing in its place, to nest less") {
      it.unwrapSingleChildBoxes()
    },
    Edit("density", "write sizes for one display: see -d") {
      it.hardcodeDensity(display.density, display.fontScale)
    },
    Edit("still", "drop animations, so that a change lands at once") {
      it.withoutDefaultAnimations().withoutExpressionAnimations()
    },
    Edit("clock", "animate by the wall clock, which Android 16 redraws for") {
      it.animationTimeAsWallClock()
    },
    Edit("clicks", "one tap runs one click, the innermost") { it.innermostClicks() },
    Edit("layers", "draw static graphics layers without a layer") { it.flattenGraphicsLayers() },
    Edit("theme", "use the fallbacks of the system's theme colors") { it.colorThemesAsFallbacks() },
    Edit("backgrounds", "draw brush and painter backgrounds in canvases of their own") {
      it.drawingInCanvases()
    },
    Edit("circle", "draw text on a circle a letter at a time") { it.textOnCircleAsGlyphs() },
    Edit("colors", "write the first color of what may change color in place of the value") {
      document ->
      val fixed = document.firstColors(theme)
      if (fixed != document) {
        notes +=
          if (
            fixed == document.firstColors(RcTheme.LIGHT) &&
              fixed == document.firstColors(RcTheme.DARK)
          ) {
            "texts and backgrounds that change color keep the first one"
          } else {
            val other = if (theme == RcTheme.DARK) "light" else "dark"
            "texts and backgrounds do not follow the theme: make a second document with -t $other"
          }
      }
      fixed
    },
    Edit("roots", "keep the square root of a size from failing before the layout") {
      it.guardedRoots()
    },
    Edit("strip", "drop remarks and debug messages") { it.stripDebugOperations() },
    Edit("optimize", "fold what is constant, drop what is repeated or never read") {
      it.optimize()
    },
    Edit("lift", "define values ahead of the layout, inside which a widget's player drops them") {
      it.valuesBeforeLayout()
    },
  )

/** A place a document has to be safe in: its player, and the edits that make it so. */
private class EditPlace(
  val name: String,
  val summary: String,
  val target: RcTargetProfile,
  val approximations: Set<RcApproximation>,
  val before: List<String>,
  val after: List<String> = emptyList(),
)

private val PLACES: List<EditPlace> =
  listOf(
    EditPlace(
      "appwidget36",
      "an app widget on Android 16",
      RcTargetProfiles.WIDGETS_V6,
      RcApproximation.entries.toSet(),
      before = listOf("inline", "values", "states", "density", "layers", "optimize", "backgrounds"),
      after = listOf("colors", "roots", "lift"),
    ),
    EditPlace(
      "appwidget37",
      "an app widget on Android 17",
      RcTargetProfiles.WIDGETS_V7,
      setOf(RcApproximation.TEXT),
      before = listOf("inline", "values", "states", "density", "optimize"),
      after = listOf("lift"),
    ),
    EditPlace(
      "wear",
      "a Wear OS widget",
      RcTargetProfiles.WEAR_WIDGETS,
      setOf(RcApproximation.TEXT, RcApproximation.THEME_COLORS),
      before = listOf("inline", "values", "states", "density", "optimize"),
    ),
    EditPlace(
      "androidx",
      "the AndroidX player in an app, which still binds the names",
      RcTargetProfiles.ANDROIDX,
      setOf(RcApproximation.TEXT),
      before = emptyList(),
    ),
  )

internal val RCEDIT =
  Tool(
    "rcedit",
    "ed, strip",
    "apply standard edits, such as making a document safe for app widgets on API 36",
    """
    usage: rcedit [-iv] [-d DENSITY[,FONTSCALE]] [-t THEME] [-e NAME=FILE]…
                  [-s NAME=FILE]… [-2] [-r NAME=FILE]… EDIT[,EDIT…] [FILE…]
           rcedit -l

      -l  list the edits, and the places that name a set of them, such as appwidget36
      -d  the display the document is for (2.625,1): widgets take sizes only as pixels
      -t  light or dark: the colors to use where a player cannot follow the theme (light)
      -e  put FILE in the document, in place of the image or the font family that rcinfo says it
          takes from elsewhere as NAME; the edit "embed" is this and no more
      -s  the data for the source NAME of a document that has the structured data operations: they
          become ordinary ones, before any other edit; the edit "data" is this and no more
      -r  the readings for the time series NAME, which a graph is drawn of: a line for each, such as
          2026-12-28T14:00:00Z,17.8
      -2  times of the day with 24 hours, where the document has them as its reader does
      -i  write each file in place
      -v  say on standard error what each edit did

    A document that has the operations of an extension becomes an ordinary one before any edit for a
    place, or with "lower", which is this and no more. Its words are then English, a graph is as it
    is now, in the time zone here, and an app has to play what was live media.

    Edits are made in the order given. A place comes with a check: what its player still cannot do
    is reported as rclint does, and the status is then 1. What it will show differently is a note.

      rcedit appwidget36 card.rc > widget.rc
      rcedit -i optimize *.rc
    """,
  ) { args ->
    val options = Options.parse("2livd:e:r:s:t:", args)
    if ('l' in options) {
      println("Places:")
      for (place in PLACES) {
        println("  ${place.name.padEnd(12)} ${place.summary}")
        println(
          "  ${"".padEnd(12)} = ${(place.before + "(its player's forms)" + place.after).joinToString(", ")}",
        )
      }
      println("\nEdits:")
      for (edit in EDITS) println("  ${edit.name.padEnd(12)} ${edit.summary}")
      return@Tool 0
    }
    val asked =
      options.operands.firstOrNull()?.split(',') ?: fail("which edits? rcedit -l lists them")
    for (name in asked) {
      if (EDITS.none { it.name == name } && PLACES.none { it.name == name }) {
        fail("no edit is called $name: rcedit -l lists them")
      }
    }
    val places = PLACES.filter { it.name in asked }
    if (places.size > 1) fail("one place at a time: ${places.joinToString(" ") { it.name }}")
    val place = places.singleOrNull()
    val paths = options.operands.drop(1).ifEmpty { listOf("-") }
    if (paths.size > 1 && 'i' !in options) fail("one file at a time, or -i to change each")

    paths.maxOf { path -> edit(options, asked, place, path) }
  }

/** Makes the edits [asked] for to one file; the status is 1 when its [place] still refuses it. */
private fun Io.edit(options: Options, asked: List<String>, place: EditPlace?, path: String): Int {
  val fixing = Fixing(display(options['d']), theme(options['t']))
  var bytes = input(path)
  val data = files(options, 's')
  if (data.isNotEmpty() || "data" in asked) {
    val unused = data.keys - dataSources(path, bytes)
    if (unused.isNotEmpty()) fail("the document has no source ${unused.joinToString(" ")}")
    val plain = encode(flattened(path, bytes, data) { fixing.notes += it })
    if ('v' in options) error("$path: data: ${bytes.size} to ${plain.size} bytes\n")
    bytes = plain
  }
  val readings = files(options, 'r')
  if (place != null || "lower" in asked || readings.isNotEmpty() || '2' in options) {
    val extended = extended(path, bytes)
    if (readings.isNotEmpty() || extended.canLower) {
      val plain = encode(extended.lowered(path, readings, '2' in options) { fixing.notes += it })
      if ('v' in options) error("$path: lower: ${bytes.size} to ${plain.size} bytes\n")
      bytes = plain
    }
  }
  var document = decode(path, bytes)
  // Read as its player will, so that what was written for another player only stays out.
  if (place != null) document = place.target.decode(bytes)
  val files = files(options, 'e')
  val images = document.bitmapUrls + document.fileImages
  val unused = files.keys - images.toSet() - document.fontFamilies.toSet()
  if (unused.isNotEmpty()) fail("the document does not load ${unused.joinToString(" ")}")
  document = document.imagesByUrl(files.keys).embedBitmapUrls(files).embedFonts(files)

  fun step(name: String, edit: (RcDocument) -> RcDocument) {
    val before = document
    document = edit(before)
    if ('v' in options) {
      val change =
        if (before == document) "nothing to do"
        else
          "${encode(before).size} to ${encode(document).size} bytes, " +
            "${plural(before.operations.size, "operation")} to ${document.operations.size}"
      error("$path: $name: $change\n")
    }
  }
  fun edit(name: String) =
    EDITS.first { it.name == name }.let { edit -> step(name) { edit.apply(fixing, it) } }

  for (name in asked - setOf("data", "lower")) {
    if (name != place?.name) {
      edit(name)
      continue
    }
    if ('d' !in options && document.needsDisplay(place.target)) {
      fixing.notes +=
        "its sizes are for a display of density ${fixing.display.density}: set another with -d"
    }
    place.before.forEach(::edit)
    step(name) { it.adapted(place, fixing) }
    place.after.forEach(::edit)
  }

  var left = false
  if (place != null) {
    for (violation in document.validateFor(place.target)) {
      left = true
      val kind = violation.kind.name.lowercase().replace('_', '-')
      error("$path:${(violation.operationIndex ?: -1) + 2}: $kind: ${violation.message}\n")
    }
    if (place.target == RcTargetProfiles.WIDGETS_V6) {
      for (index in document.sizedBySizes()) {
        left = true
        error(
          "$path:${index + 2}: measured-size: this is sized by the size of a component, which is not known yet when a widget is laid out\n",
        )
      }
    }
    for (url in document.bitmapUrls) {
      left = true
      error("$path:1: image-url: nothing loads $url there: put the image in with -e\n")
    }
  }
  for (note in fixing.notes) error("$path: note: $note\n")
  writeEdited(options, path, document)
  return if (left) 1 else 0
}

/** This document with the images that are in the files [paths] named as those at a URL are. */
private fun RcDocument.imagesByUrl(paths: Set<String>): RcDocument =
  copy(
    operations =
      operations.map {
        if (
          it is RcBitmapData &&
            it.encoding == RcBitmapData.ENCODING_FILE &&
            it.data.decodeToString() in paths
        ) {
          it.copy(encoding = RcBitmapData.ENCODING_URL)
        } else it
      },
  )

/** The files that each [option] names, as NAME=FILE. */
private fun Io.files(options: Options, option: Char): Map<String, ByteArray> =
  options.all(option).associate { pair ->
    val file = pair.substringAfterLast('=')
    pair.substringBeforeLast('=', "").ifEmpty { fail("-$option takes NAME=FILE") } to input(file)
  }

private fun theme(text: String?): Int =
  when (text) {
    null,
    "light" -> RcTheme.LIGHT
    "dark" -> RcTheme.DARK
    else -> fail("-t takes light or dark")
  }

private fun display(text: String?): RcDisplay {
  if (text == null) return RcDisplay.DEFAULT
  val numbers = text.split(',').map { it.toFloatOrNull() ?: 0f }
  if (numbers.size > 2 || numbers.any { it <= 0 || !it.isFinite() })
    fail("-d takes 2.625 or 2.625,1.3")
  return RcDisplay(numbers[0], numbers.getOrElse(1) { 1f })
}

private fun RcDocument.adapted(place: EditPlace, fixing: Fixing): RcDocument {
  // An approximation is made only where it is needed, and only then is there something to say.
  val exact = adaptTo(place.target, emptySet(), fixing.display)
  val adapted = adaptTo(place.target, place.approximations, fixing.display)
  for (text in adapted.approximations) {
    val dropped = text.dropped.joinToString()
    if (dropped.isNotEmpty())
      fixing.notes += "the text of component ${text.componentId} loses its $dropped"
  }
  for (approximation in place.approximations - RcApproximation.TEXT) {
    val without = adaptTo(place.target, place.approximations - approximation, fixing.display)
    if (without.document != adapted.document) fixing.notes += WHAT.getValue(approximation)
  }
  fixing.notes += adapted.notices.map { it.message }
  return if (adapted.document == exact.document) exact.document else adapted.document
}

private val WHAT: Map<RcApproximation, String> =
  mapOf(
    RcApproximation.THEME_COLORS to "the system's theme colors became their fallbacks",
    RcApproximation.WALL_CLOCK_ANIMATION to
      "animations follow the wall clock: one that plays once will be over",
    RcApproximation.INNERMOST_CLICK to
      "a click around other clicks moved onto the parts without one",
  )

/**
 * This document with the values its layout reads defined before the layout, and each component's
 * size read directly inside the component. A widget's player on Android 16 keeps only texts and
 * bitmaps of what a layout component holds, so a value defined there would be missing, silently.
 * What is drawn or decided in a canvas, a loop or a condition stays, since it is only right there.
 *
 * `platformWidgetDocument` in `rc-widget-launcher-core` does the same on an Android device.
 */
private fun RcDocument.valuesBeforeLayout(): RcDocument {
  val root = operations.indexOfFirst { it is RcRootLayout }
  if (root < 0) return this
  val measured = measuredComponents(operations)
  val sizes =
    operations
      .drop(root)
      .filterIsInstance<RcComponentValue>()
      .mapNotNull { value -> measured[value.componentId]?.let { value.copy(componentId = it) } }
      .groupBy { it.componentId }
  val values = ArrayList<RcOperation>()
  val body = ArrayList<RcOperation>()
  // Whether a value may leave each container that is open.
  val open = ArrayDeque<Boolean>()
  for (operation in operations.drop(root)) {
    val free = open.lastOrNull() ?: false
    when {
      operation is RcComponentValue && operation.componentId in measured -> {}
      free && operation.isValue -> values += operation
      else -> body += operation
    }
    val component = componentId(operation)
    if (operation is RcCanvasContent) body += sizes[operation.componentId].orEmpty()
    if (operation.opcode in RcOpcodes.CONTAINER_STARTS) {
      val passes =
        operation is RcClickModifier || (component != null && operation.opcode !in CANVASES)
      open.addLast((open.lastOrNull() ?: true) && passes)
    }
    if (operation.opcode == RcOpcodes.CONTAINER_END) open.removeLastOrNull()
  }
  val contents = operations.filterIsInstance<RcCanvasContent>().map { it.componentId }.toSet()
  return copy(
    operations = operations.take(root) + values + body + (sizes - contents).values.flatten(),
  )
}

/**
 * Each component's id with the id of the component to read its size from. Android 16 measures
 * neither a layout's content nor a canvas: a size of the first is not a number, which stops the
 * player when an expression reads it. A content is as large as the component it is in, and a
 * canvas's size is read from its `CanvasContent`.
 */
private fun measuredComponents(operations: List<RcOperation>): Map<Int, Int> {
  val measured = HashMap<Int, Int>()
  val open = ArrayDeque<RcOperation>()
  for (operation in operations) {
    val id = componentId(operation)
    if (id != null) {
      measured[id] = id
      if (operation is RcLayoutContent) {
        open.lastOrNull()?.let(::componentId)?.let { measured[id] = it }
      }
      if (operation is RcCanvasContent) {
        for (around in open.reversed()) {
          measured[componentId(around) ?: break] = id
          if (around is RcCanvasLayout) break
        }
      }
    }
    if (operation.opcode in RcOpcodes.CONTAINER_STARTS) open.addLast(operation)
    if (operation.opcode == RcOpcodes.CONTAINER_END) open.removeLastOrNull()
  }
  return measured
}

private val CANVASES: Set<Int> = setOf(RcOpcodes.LAYOUT_CANVAS_CONTENT, RcOpcodes.CANVAS_OPERATIONS)

/** The id of the layout component [operation] opens, or null when it opens none. */
internal fun componentId(operation: RcOperation): Int? =
  if (operation.opcode !in RcOpcodes.CONTAINER_STARTS) null
  else writeOperation(operation)["componentId"].orNull()?.int()

internal val RcOperation.isValue: Boolean
  get() =
    this is RcTextData ||
      this is RcTextFromFloat ||
      this is RcTextMerge ||
      this is RcTextLookup ||
      this is RcTextLookupInt ||
      this is RcTextLength ||
      this is RcFloatConstant ||
      this is RcFloatExpression ||
      this is RcIntegerConstant ||
      this is RcIntegerExpression ||
      this is RcColorConstant ||
      this is RcColorExpression ||
      this is RcColorAttribute ||
      this is RcNamedVariable ||
      this is RcIdList ||
      this is RcPathData
