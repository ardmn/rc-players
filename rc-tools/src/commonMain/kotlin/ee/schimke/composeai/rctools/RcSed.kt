package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

internal val RCSED =
  Tool(
    "rcsed",
    "sed",
    "edit a document an operation at a time, as sed does a file by the line",
    """
    usage: rcsed [-nEts] [-i[SUFFIX]] SCRIPT [FILE…]
           rcsed [-nEts] [-i[SUFFIX]] [-e SCRIPT]… [-f SCRIPTFILE]… [FILE…]

      -n  print only what p asks for, as text, and write no document
      -t  work on the characters of each text instead: rcsed -t 's/Hello/Say "hi"/'
      -E  extended patterns: (a|b)+ rather than \(a\|b\)\+
      -i  edit each file in place, keeping the old one if there is a SUFFIX
      -s  count each file's lines apart; with -i they are

    SCRIPT is GNU sed's. A line is an operation as rccat -qa prints it, less the indent:

      rcsed 's/fontSize=16/fontSize=20/' card.rc > large.rc

    An address may also be an operation's name: rcsed 'TextData s/Hello/Hi/'. All of sed's commands
    are here: { } = a b c d D F g G h H i l n N p P q Q r R s t T v w W x y z, but not e.

    What differs, so that the result is a document, and not with -n: d and c take all that is in a
    container with it, and leave a ContainerEnd that ends something else; q ends what is open; r
    takes a document's operations as well as lines; and what = l and F print goes to standard error.
    """,
  ) { args ->
    val options = Options.parse("nErtsi?e:f:l:", args)
    val scripts =
      options.given.mapNotNull { (option, value) ->
        when (option) {
          'e' -> value
          'f' -> input(value).decodeToString()
          else -> null
        }
      }
    val script =
      if (scripts.isEmpty()) options.operands.firstOrNull() ?: fail("no script")
      else scripts.joinToString("\n")
    val files =
      (if (scripts.isEmpty()) options.operands.drop(1) else options.operands).ifEmpty {
        listOf("-")
      }
    val inPlace = 'i' in options
    val quiet = 'n' in options || script.startsWith("#n\n")
    if (quiet && inPlace) fail("-n writes no document, so -i has nothing to write")
    if (!quiet && !inPlace && files.size > 1) {
      fail("one file at a time, or -i to edit each: ${files.joinToString(" ")}")
    }
    val extended = 'E' in options || 'r' in options
    val texts = 't' in options
    val commands = SedParser(script, extended, texts).commands()
    val sed = Sed(this, commands, quiet, texts, options.whole('l', 70))
    val status: Int
    if (inPlace || 's' in options || !quiet) {
      var last = 0
      for (path in files) {
        val listing = listing(path)
        sed.start(listOf(path to listing))
        last = sed.run()
        if (quiet) {
          if (sed.quit) break
          continue
        }
        val suffix = options['i'].orEmpty()
        if (inPlace && suffix.isNotEmpty()) {
          val name = path.substringAfterLast('/')
          val kept = if ('*' in suffix) suffix.replace("*", name) else name + suffix
          val directory = if ('/' in kept) "" else path.dropLast(name.length)
          writeFile(directory + kept, input(path))
        }
        writeEdited(options, path, sed.document(listing))
        if (sed.quit) break
      }
      status = last
    } else {
      sed.start(files.map { it to listing(it) })
      status = sed.run()
    }
    status
  }

/** A line of the input: what a script sees of it, and what it is again once edited. */
private class SedLine(
  val number: Int,
  val file: String,
  val text: String,
  val operation: RcOperation?,
  val whole: (String) -> String,
)

private class Sed(
  private val io: Io,
  private val commands: List<SedCommand>,
  private val quiet: Boolean,
  private val texts: Boolean,
  private val wrap: Int,
) {
  private var lines = emptyList<SedLine>()
  private var next = 0
  /** What comes out, when it is to be a document. */
  private val out = ArrayList<String>()
  private val known = HashMap<String, RcOperation>()
  private var pattern = ""
  private var hold = ""
  private var line = SedLine(0, "-", "", null) { it }
  private var substituted = false
  /** Whether the script has ended everything, the files after this one too. */
  var quit = false
    private set

  private val queue = ArrayList<() -> Unit>()
  private val written = HashSet<String>()
  private val reading = HashMap<String, ArrayDeque<String>>()

  fun start(files: List<Pair<String, Listing>>) {
    out.clear()
    known.clear()
    next = 0
    quit = false
    pattern = ""
    hold = ""
    var before = 0
    lines = files.flatMap { (path, listing) ->
      val from = before
      before += listing.count
      listing.lines.mapIndexed { at, json ->
        val operation = if (at == 0) null else listing.document.operations[at - 1]
        val whole = describe(json, whole = true)
        if (operation != null) known[whole] = operation
        val field = if (texts) SHOWN[json.op]?.single() else null
        when {
          !texts -> SedLine(from + at + 1, path, whole, operation) { it }
          field == null -> SedLine(from + at + 1, path, whole, operation) { UNSEEN }
          else ->
            SedLine(from + at + 1, path, json[field].string(), operation) {
              describe(JsonObject(json + (field to JsonPrimitive(it))), whole = true)
            }
        }
      }
    }
    commands.forEach { it.reset() }
    // As sed's: a file that w names is there, and empty, however little is written.
    for (path in commands.mapNotNull { it.output }) {
      if (path !in STANDARD && written.add(path)) io.writeFile(path, ByteArray(0))
    }
  }

  fun document(listing: Listing): RcDocument {
    val document = documentIn(out, known)
    val left = balance(document.operations) - balance(listing.document.operations)
    if (left == 0) {
      if (isNested(listing.document.operations) && !isNested(document.operations)) {
        fail("the result has a ContainerEnd before what it ends")
      }
      return document
    }
    // Cut short by q, what is still open ends there.
    if (quit && left > 0) {
      val end = operationOf(fieldsIn("ContainerEnd"))
      return document.copy(operations = document.operations + List(left) { end })
    }
    fail(
      if (left > 0) "the result has ${plural(left, "container")} that nothing ends"
      else "the result has ${plural(-left, "ContainerEnd")} too many",
    )
  }

  /** Prints or keeps a line of the result. */
  private fun emit(text: String) {
    if (quiet) io.println(shown(text)) else out += line.whole(text)
  }

  /** A person is spared the bytes of a picture; a program reads them. */
  private fun shown(text: String) = if (io.terminal) shortened(text) else text

  /** What is about the document rather than in it. */
  private fun say(text: String) = if (quiet) io.println(text) else io.error(text + "\n")

  private fun read(): Boolean {
    while (next < lines.size) {
      val taken = lines[next++]
      if (texts && taken.operation.let { it == null || taken.whole("") == UNSEEN }) {
        if (!quiet) out += taken.text
        continue
      }
      line = taken
      // What t asks about is since a line was read, by n and N too, but not by D's going again.
      substituted = false
      return true
    }
    return false
  }

  private val last: Boolean
    get() =
      if (!texts) next == lines.size
      else (next until lines.size).none { lines[it].whole("") != UNSEEN }

  private fun flush() {
    queue.forEach { it() }
    queue.clear()
  }

  fun run(): Int {
    var status = 0
    var again = false
    try {
      while (again || read()) {
        if (!again) pattern = line.text
        again = false
        when (val end = cycle()) {
          End.Print -> if (!quiet) emit(pattern)
          End.Delete -> {}
          End.Again -> again = true
          is End.Quit -> {
            if (end.print && !quiet) emit(pattern)
            status = end.status
            quit = true
          }
        }
        flush()
        if (quit) break
      }
      // What a script does not see still passes.
      if (texts && !quit) while (read()) Unit
    } finally {
      flush()
    }
    return status
  }

  private sealed interface End {
    data object Print : End

    data object Delete : End

    data object Again : End

    class Quit(val status: Int, val print: Boolean) : End
  }

  private fun cycle(): End {
    var at = 0
    while (at < commands.size) {
      val command = commands[at]
      if (!command.applies(line, last, pattern)) {
        at = if (command.name == '{') command.jump else at + 1
        continue
      }
      at++
      when (command.name) {
        '{',
        '}',
        ':',
        'v' -> {}
        '=' -> say(line.number.toString())
        'a' -> queue += { emitLines(command.text) }
        'i' -> emitLines(command.text)
        'c' -> {
          delete()
          if (!command.continues(next)) emitLines(command.text)
          return End.Delete
        }
        'b' -> at = command.jump
        't' ->
          if (substituted) {
            substituted = false
            at = command.jump
          }
        'T' -> if (substituted) substituted = false else at = command.jump
        'd' -> {
          delete()
          return End.Delete
        }
        'D' -> {
          if ('\n' !in pattern) {
            delete()
            return End.Delete
          }
          pattern = pattern.substringAfter('\n')
          return End.Again
        }
        'F' -> say(line.file)
        'g' -> pattern = hold
        'G' -> pattern += "\n" + hold
        'h' -> hold = pattern
        'H' -> hold += "\n" + pattern
        'x' -> pattern = hold.also { hold = pattern }
        'l' -> unambiguous(shown(pattern), command.number ?: wrap).forEach(::say)
        'n' -> {
          // As GNU's: with nothing left it prints and ends, without the rest of the script.
          if (last) return End.Print
          if (!quiet) emit(pattern)
          flush()
          read()
          pattern = line.text
        }
        'N' -> {
          if (last) return End.Print
          flush()
          read()
          pattern += "\n" + line.text
        }
        'p' -> emit(pattern)
        'P' -> emit(pattern.substringBefore('\n'))
        'q' -> return End.Quit(command.number ?: 0, print = true)
        'Q' -> return End.Quit(command.number ?: 0, print = false)
        'r' -> queue += { linesOf(command.text).forEach(::emitLines) }
        'R' -> {
          val text = reading.getOrPut(command.text) { ArrayDeque(linesOf(command.text)) }
          text.removeFirstOrNull()?.let { queue += { emitLines(it) } }
        }
        's' -> substitute(command)
        'w' -> write(command.text, pattern)
        'W' -> write(command.text, pattern.substringBefore('\n'))
        'y' -> pattern = pattern.map { c -> command.letters[c] ?: c }.joinToString("")
        'z' -> pattern = ""
      }
    }
    return End.Print
  }

  private fun emitLines(text: String) = if (quiet) io.println(text) else out += text.lines()

  /** Drops the pattern space and, from a document, what is in a container it opens. */
  private fun delete() {
    var open = 0
    if (texts || quiet) return
    val held = pattern.lines().mapNotNull(::operation)
    for (operation in held) {
      if (operation.opens) open++
      if (operation.closes) {
        // The end of something that stays, so it stays too.
        if (open == 0) emitLines("ContainerEnd") else open--
      }
    }
    while (open > 0 && next < lines.size) {
      val skipped = lines[next++]
      if (skipped.operation?.opens == true) open++
      if (skipped.operation?.closes == true) open--
      commands.forEach { it.pass(skipped) }
    }
  }

  private fun operation(text: String): RcOperation? =
    known[text]
      ?: try {
        operationOf(fieldsIn(text))
      } catch (_: ToolFailure) {
        null
      }

  private fun substitute(command: SedCommand) {
    val by = command.substitution ?: return
    val (text, count) = by.pattern().replaced(pattern, by.from, by.all) { by.replacement.of(it) }
    if (count == 0) return
    pattern = text
    substituted = true
    if (by.print) emit(pattern)
    by.output?.let { write(it, pattern) }
  }

  private fun write(path: String, text: String) {
    when (path) {
      "/dev/stdout" -> say(text)
      "/dev/stderr" -> io.error(text + "\n")
      else -> io.appendFile(path, (text + "\n").encodeToByteArray())
    }
  }

  /** A file's lines, or, of a document, its operations. */
  /** The lines `r` adds; a file that cannot be read has none, as sed has it. */
  private fun linesOf(path: String): List<String> {
    val bytes =
      try {
        io.input(path)
      } catch (_: ToolFailure) {
        return emptyList()
      }
    if (bytes.isEmpty()) return emptyList()
    val document =
      try {
        decode(path, bytes)
      } catch (_: ToolFailure) {
        return bytes.decodeToString().removeSuffix("\n").lines()
      }
    return Listing(document).lines.drop(1).map { describe(it, whole = true) }
  }

  private companion object {
    /** What a line that `-t` passes over is made into. */
    const val UNSEEN = "\u0000"
    val STANDARD = setOf("/dev/stdout", "/dev/stderr")
  }
}

/** [text] as `l` prints it: what cannot be seen escaped, folded at [width], and ending in `$`. */
private fun unambiguous(text: String, width: Int): List<String> {
  val pieces = ArrayList<String>()
  for (byte in text.encodeToByteArray()) {
    val code = byte.toInt() and 0xff
    pieces +=
      when (code) {
        '\\'.code -> "\\\\"
        7 -> "\\a"
        8 -> "\\b"
        12 -> "\\f"
        10 -> "\\n"
        13 -> "\\r"
        9 -> "\\t"
        11 -> "\\v"
        in 32..126 -> code.toChar().toString()
        else -> "\\" + code.toString(8).padStart(3, '0')
      }
  }
  val lines = ArrayList<String>()
  val line = StringBuilder()
  for (piece in pieces) {
    if (width > 1 && line.length + piece.length > width - 1) {
      lines += "$line\\"
      line.clear()
    }
    line.append(piece)
  }
  return lines + "$line$"
}

private sealed interface Address {
  class Line(val number: Int) : Address

  data object Last : Address

  class Step(val first: Int, val by: Int) : Address

  class Named(val name: String) : Address

  class Matching(val pattern: () -> Pattern) : Address

  /** The end of a range, so many lines on. */
  class After(val count: Int) : Address

  /** The end of a range, at the next line that is a multiple. */
  class Multiple(val of: Int) : Address
}

/** The text that takes a match's place, with `&`, `\1` and GNU's changes of case. */
internal class Replacement(private val parts: List<Part>) {
  internal sealed interface Part {
    class Literal(val text: String) : Part

    class Group(val number: Int) : Part

    /** `\U`, `\L` or `\E` from here on, or `\u`, `\l` for the next character. */
    class Case(val kind: Char) : Part
  }

  fun of(match: Match): String = buildString {
    var mode = 'E'
    var once = ' '
    for (part in parts) {
      val text =
        when (part) {
          is Part.Literal -> part.text
          is Part.Group ->
            if (part.number < match.groups) match.group(part.number).orEmpty()
            else fail("no group \\${part.number} in the pattern")
          is Part.Case -> {
            if (part.kind in "ul") once = part.kind
            else {
              mode = part.kind
              once = ' '
            }
            continue
          }
        }
      if (text.isEmpty()) continue
      val cased =
        when (mode) {
          'U' -> text.uppercase()
          'L' -> text.lowercase()
          else -> text
        }
      append(
        when (once) {
          'u' -> cased.take(1).uppercase() + cased.drop(1)
          'l' -> cased.take(1).lowercase() + cased.drop(1)
          else -> cased
        },
      )
      once = ' '
    }
  }
}

private class Substitution(
  val pattern: () -> Pattern,
  val replacement: Replacement,
  val from: Int,
  val all: Boolean,
  val print: Boolean,
  val output: String?,
)

private class SedCommand(
  private val from: Address?,
  private val to: Address?,
  private val inverted: Boolean,
  val name: Char,
  val text: String = "",
  val number: Int? = null,
  val substitution: Substitution? = null,
  val letters: Map<Char, Char> = emptyMap(),
) {
  /** Where a block, once passed over, or a branch goes on. */
  var jump = 0
  private var active = false
  private var started = false
  private var ends = 0

  val output: String?
    get() = if (name in "wW") text else substitution?.output

  init {
    reset()
  }

  fun reset() {
    active = (from as? Address.Line)?.number == 0
    started = active
  }

  fun applies(line: SedLine, last: Boolean, pattern: String): Boolean =
    selects(line, last, pattern) != inverted

  /** For `c`: whether the range goes on past what it just took, up to line [next]. */
  fun continues(next: Int): Boolean {
    if (to == null || inverted || !active) return false
    if (to !is Address.Matching && to !is Address.Named && to != Address.Last && next >= ends) {
      active = false
    }
    return active
  }

  /** Ends a range at a line that went with its container. */
  fun pass(line: SedLine) {
    if (
      active &&
        (to is Address.Matching || to is Address.Named) &&
        matches(to, line, false, line.text)
    ) {
      active = false
    }
  }

  private fun selects(line: SedLine, last: Boolean, pattern: String): Boolean {
    if (from == null) return true
    if (to == null) return matches(from, line, last, pattern)
    if (active) {
      return when (to) {
        is Address.Matching,
        is Address.Named -> {
          if (matches(to, line, last, pattern)) active = false
          true
        }
        Address.Last -> true
        else -> {
          val end = if (to is Address.Line) to.number else ends
          if (line.number >= end) active = false
          // As sed's: past its end, which n went over, a range counted in lines still takes one.
          to !is Address.Line || line.number <= end
        }
      }
    }
    if (from is Address.Line) {
      // As sed's: a range from a line that n or N went past begins late, but only once.
      if (started || line.number < from.number) return false
      if (to is Address.Line && line.number > maxOf(from.number, to.number)) return false
      started = true
    } else if (!matches(from, line, last, pattern)) return false
    // As sed's: an end already behind selects the one line.
    ends =
      when (to) {
        is Address.Line -> to.number
        is Address.After -> line.number + to.count
        is Address.Multiple -> if (to.of <= 0) line.number else (line.number / to.of + 1) * to.of
        else -> Int.MAX_VALUE
      }
    active = ends > line.number
    return true
  }

  private fun matches(address: Address, line: SedLine, last: Boolean, pattern: String): Boolean =
    when (address) {
      is Address.Line -> line.number == address.number
      Address.Last -> last
      is Address.Step ->
        if (address.by <= 0) line.number == address.first
        else line.number >= address.first && (line.number - address.first) % address.by == 0
      is Address.Named -> {
        val said = pattern.takeWhile(Char::isLetterOrDigit)
        said == address.name
      }
      is Address.Matching -> address.pattern().matches(pattern)
      is Address.After,
      is Address.Multiple -> false
    }
}

private class SedParser(
  private val script: String,
  extended: Boolean,
  private val texts: Boolean,
) {
  private var at = 0
  private val syntax = if (extended) Syntax.EXTENDED else Syntax.BASIC
  /** The pattern last used, which an empty one stands for. */
  private var used: Pattern? = null

  fun commands(): List<SedCommand> {
    val found = ArrayList<SedCommand>()
    val blocks = ArrayList<Int>()
    while (true) {
      while (peek()?.let { it == ';' || it.isWhitespace() } == true) at++
      if (peek() == null) break
      if (peek() == '#') {
        skipLine()
        continue
      }
      val command = command()
      when (command.name) {
        '{' -> blocks += found.size
        '}' -> found[blocks.removeLastOrNull() ?: fail("a { before }")].jump = found.size + 1
      }
      found += command
      if (command.name in "{:") continue
      while (peek() == ' ' || peek() == '\t' || peek() == '\r') at++
      val after = peek() ?: continue
      if (after !in ";\n#}" && command.name != '}') fail("; before the next command, not $after")
    }
    if (blocks.isNotEmpty()) fail("a } for each {")
    if (found.isEmpty()) fail("a command")
    val labels =
      found.withIndex().filter { it.value.name == ':' }.associate { (i, it) -> it.text to i }
    for (command in found) {
      if (command.name !in "btT") continue
      command.jump =
        if (command.text.isEmpty()) found.size
        else labels[command.text] ?: fail("a label called ${command.text}, which there is not,")
    }
    return found
  }

  private fun command(): SedCommand {
    val from = address(first = true)
    var to: Address? = null
    spaces()
    if (from != null && peek() == ',') {
      at++
      to = address(first = false) ?: fail("an address after ,")
    }
    if (from is Address.Line && from.number == 0 && to !is Address.Matching) {
      fail("a pattern to end a range from line 0")
    }
    spaces()
    var inverted = false
    while (peek() == '!') {
      inverted = true
      at++
      spaces()
    }
    val name = peek() ?: fail("a command")
    at++
    if (texts && name in "aciDGHNPrR") {
      fail("a command for one text, which $name is not: with -t, use s y d p h g x and the like,")
    }
    fun plain(text: String = "", number: Int? = null) =
      SedCommand(from, to, inverted, name, text, number)
    return when (name) {
      '{',
      '=',
      'd',
      'D',
      'F',
      'g',
      'G',
      'h',
      'H',
      'n',
      'N',
      'p',
      'P',
      'x',
      'z' -> plain()
      '}' -> if (from != null) fail("no address before }") else plain()
      ':' -> {
        if (from != null) fail("no address before a label")
        plain(label().ifEmpty { fail("a label's name") })
      }
      'b',
      't',
      'T',
      'v' -> plain(label())
      'a',
      'c',
      'i' -> plain(text())
      'r',
      'R',
      'w',
      'W' -> plain(rest().ifEmpty { fail("a file's name") })
      'l',
      'q',
      'Q' -> {
        spaces()
        plain(number = digits().toIntOrNull())
      }
      's' -> SedCommand(from, to, inverted, name, substitution = substitution())
      'y' -> {
        val delimiter = next()
        val letters = letters(delimited(delimiter))
        val others = letters(delimited(delimiter))
        if (letters.length != others.length) fail("as many characters on both sides of y")
        SedCommand(
          from,
          to,
          inverted,
          name,
          letters = letters.indices.reversed().associate { letters[it] to others[it] },
        )
      }
      'e' -> fail("no command e, which runs others: rcawk has system() for that,")
      else -> fail("a command, not $name")
    }
  }

  private fun address(first: Boolean): Address? {
    spaces()
    val c = peek() ?: return null
    return when {
      c.isDigit() -> {
        val number = digits().toIntOrNull() ?: fail("a line number")
        if (first && peek() == '~') {
          at++
          Address.Step(number, digits().toIntOrNull() ?: 0)
        } else Address.Line(number)
      }
      c == '$' -> Address.Last.also { at++ }
      !first && (c == '+' || c == '~') -> {
        at++
        val number = digits().toIntOrNull() ?: fail("a number after $c")
        if (c == '+') Address.After(number) else Address.Multiple(number)
      }
      c == '/' || c == '\\' -> {
        at++
        val delimiter = if (c == '/') c else next()
        val source = delimited(delimiter, brackets = true)
        var ignoreCase = false
        var lines = false
        while (peek() == 'I' || peek() == 'M') if (next() == 'I') ignoreCase = true
        else lines = true
        Address.Matching(pattern(source, ignoreCase, lines))
      }
      else -> {
        // No run of commands looks like an operation's name.
        val name = NAME.matchAt(script, at)?.value ?: return null
        at += name.length
        Address.Named(name)
      }
    }
  }

  private fun pattern(source: String, ignoreCase: Boolean, lines: Boolean): () -> Pattern {
    if (source.isEmpty()) return { used ?: fail("a pattern used before the empty one") }
    val regex = posixPattern(source, syntax, ignoreCase, lines)
    return { regex.also { used = it } }
  }

  private fun substitution(): Substitution {
    val delimiter = next()
    if (delimiter == '\n' || delimiter == '\\') fail("a character to part s's sides")
    val source = delimited(delimiter, brackets = true)
    val replacement = replacement(delimited(delimiter, keep = true), delimiter)
    var all = false
    var print = false
    var from = 1
    var ignoreCase = false
    var lines = false
    var output: String? = null
    while (output == null) {
      when (peek()) {
        'g' -> if (all) fail("one g") else all = true
        'p' -> if (print) fail("one p") else print = true
        'i',
        'I' -> ignoreCase = true
        'm',
        'M' -> lines = true
        'w' -> {
          at++
          output = rest().ifEmpty { fail("a file's name") }
          continue
        }
        'e' -> fail("no flag e, which runs commands,")
        in '0'..'9' -> {
          from = digits().toIntOrNull()?.takeIf { it > 0 } ?: fail("which match, from 1")
          continue
        }
        else -> break
      }
      at++
    }
    if (source.isEmpty() && (ignoreCase || lines)) fail("a pattern for its flags")
    return Substitution(pattern(source, ignoreCase, lines), replacement, from, all, print, output)
  }

  private fun replacement(source: String, delimiter: Char): Replacement {
    val parts = ArrayList<Replacement.Part>()
    val literal = StringBuilder()
    fun add(part: Replacement.Part) {
      if (literal.isNotEmpty()) parts += Replacement.Part.Literal(literal.toString())
      literal.clear()
      parts += part
    }
    var i = 0
    while (i < source.length) {
      val c = source[i++]
      if (c == '&') {
        add(Replacement.Part.Group(0))
        continue
      }
      if (c != '\\' || i == source.length) {
        literal.append(c)
        continue
      }
      val number = numbered(source, i)
      if (number != null) {
        literal.append(number.first)
        i = number.second
        continue
      }
      when (val escaped = source[i++]) {
        delimiter -> literal.append(escaped)
        in '0'..'9' -> add(Replacement.Part.Group(escaped.digitToInt()))
        'U',
        'L',
        'E',
        'u',
        'l' -> add(Replacement.Part.Case(escaped))
        else -> literal.append(CONTROLS[escaped] ?: escaped)
      }
    }
    if (literal.isNotEmpty()) parts += Replacement.Part.Literal(literal.toString())
    return Replacement(parts)
  }

  private fun letters(source: String): String = buildString {
    var i = 0
    while (i < source.length) {
      val c = source[i++]
      val number = if (c == '\\') numbered(source, i) else null
      if (number != null) {
        append(number.first)
        i = number.second
      } else if (c != '\\' || i == source.length) append(c)
      else
        when (val escaped = source[i++]) {
          '\\' -> append('\\')
          else -> CONTROLS[escaped]?.let(::append) ?: append(c).append(escaped)
        }
    }
  }

  /**
   * What `a`, `i` and `c` add: to the end of the line, and past one that ends in a backslash. The
   * newline that ends it stays, to end the command.
   */
  private fun text(): String {
    spaces()
    var ownLine = false
    if (peek() == '\\') {
      at++
      // Spaces after the backslash are part of the text, unless it is on a line of its own.
      val from = at
      spaces()
      if (peek() == '\n') {
        at++
        ownLine = true
      } else at = from
    }
    val text = StringBuilder()
    while (true) {
      val c = peek() ?: break
      if (c == '\n') break
      at++
      if (c != '\\') text.append(c)
      else {
        val escaped = peek() ?: break
        at++
        text.append(if (escaped == 't') '\t' else if (escaped == 'n') '\n' else escaped)
      }
    }
    if (text.isEmpty() && (!ownLine || peek() == null)) fail("the text to add")
    return text.toString()
  }

  private fun label(): String {
    spaces()
    val from = at
    while (peek()?.let { !it.isWhitespace() && it != ';' && it != '}' } == true) at++
    return script.substring(from, at)
  }

  private fun rest(): String {
    spaces()
    val from = at
    skipLine()
    return script.substring(from, at)
  }

  private fun skipLine() {
    while (peek()?.let { it != '\n' } == true) at++
  }

  private fun digits(): String {
    val from = at
    while (peek()?.let { it in '0'..'9' } == true) at++
    return script.substring(from, at)
  }

  private fun peek(): Char? = script.getOrNull(at)

  private fun next(): Char = script.getOrNull(at++) ?: fail("more")

  private fun spaces() {
    while (peek() == ' ' || peek() == '\t') at++
  }

  /**
   * The text up to [delimiter]; one after a backslash is part of it, and [keep]s the backslash.
   * With [brackets], as in a pattern, one in a bracket is part of it too.
   */
  private fun delimited(
    delimiter: Char,
    keep: Boolean = false,
    brackets: Boolean = false,
  ): String = buildString {
    while (true) {
      val bracket = if (brackets) BRACKET.matchAt(script, at)?.value else null
      if (bracket != null) {
        at += bracket.length
        append(bracket.replace("\\$delimiter", "$delimiter"))
        continue
      }
      val c = script.getOrNull(at++) ?: fail("a closing $delimiter")
      if (c == delimiter) break
      if (c == '\\' && at < script.length) {
        val escaped = script[at++]
        if (escaped != delimiter || keep) append('\\')
        append(escaped)
      } else append(c)
    }
  }

  private fun fail(expected: String): Nothing =
    ee.schimke.composeai.rctools.fail(
      "script, at character ${at.coerceAtMost(script.length)}: expected $expected",
    )

  private companion object {
    val NAME = Regex("[A-Z][A-Za-z]{3,}")
    val BRACKET = Regex("""\[\^?]?(?:\[([:.=]).*?\1]|[^]\n])*]""")
    val CONTROLS =
      mapOf(
        'n' to '\n',
        't' to '\t',
        'r' to '\r',
        'f' to '\u000c',
        'v' to '\u000b',
        'a' to '\u0007',
      )
  }
}
