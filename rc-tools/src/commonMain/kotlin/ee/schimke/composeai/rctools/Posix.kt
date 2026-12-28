package ee.schimke.composeai.rctools

/**
 * The character that a number after a backslash at [at] in [source] stands for, and where it ends:
 * `\x41`, and in sed `\d065` and `\o101`, or in awk `\101`.
 */
internal fun numbered(source: String, at: Int, awk: Boolean = false): Pair<Char, Int>? {
  val kind = source.getOrNull(at) ?: return null
  val (radix, most) =
    when {
      kind == 'x' -> 16 to 2
      kind == 'd' && !awk -> 10 to 3
      kind == 'o' && !awk -> 8 to 3
      kind in '0'..'7' && awk -> 8 to 3
      else -> return null
    }
  val from = if (kind.isDigit()) at else at + 1
  val digits = source.drop(from).take(most).takeWhile { it.digitToIntOrNull(radix) != null }
  val code = digits.toIntOrNull(radix) ?: return null
  return code.toChar() to from + digits.length
}

/** The patterns sed and awk take, which differ in what a backslash is for. */
internal enum class Syntax {
  /** POSIX basic, with GNU's `\+`, `\?` and `\|`: what sed takes. */
  BASIC,
  /** POSIX extended: what `sed -E` takes. */
  EXTENDED,
  /** Extended, with awk's escapes inside brackets too. */
  AWK,
}

private data class PatternKey(
  val pattern: String,
  val syntax: Syntax,
  val ignoreCase: Boolean,
  val lines: Boolean,
)

private val compiled = HashMap<PatternKey, Pattern>()

/** [pattern] ready to match. With [lines], `^` and `$` match at each line within the text. */
internal fun posixPattern(
  pattern: String,
  syntax: Syntax,
  ignoreCase: Boolean = false,
  lines: Boolean = false,
): Pattern =
  compiled.getOrPut(PatternKey(pattern, syntax, ignoreCase, lines)) {
    val parser = PatternParser(pattern, syntax, ignoreCase, lines)
    Pattern(pattern, Compiler(pattern).program(parser.parse()), parser.groups, parser.refersBack)
  }

/** Where a match is in [text], and its groups. */
internal class Match(private val text: String, private val spans: IntArray) {
  val start: Int
    get() = spans[0]

  val end: Int
    get() = spans[1]

  val value: String
    get() = text.substring(start, end)

  /** How many groups the pattern has, with the whole match as group 0. */
  val groups: Int
    get() = spans.size / 2

  /** The text of a group, or null for one that took no part. */
  fun group(number: Int): String? =
    if (start(number) < 0) null else text.substring(spans[2 * number], spans[2 * number + 1])

  fun start(number: Int): Int = if (spans[2 * number + 1] < 0) -1 else spans[2 * number]
}

/**
 * A POSIX pattern. Of the matches it finds the first, and of those the longest, which Kotlin's
 * Regex does not: that takes the first alternative that will do, and on Kotlin/Native runs out of
 * stack on long text or a repeat of a repeat. This reads the text once, whatever the pattern,
 * unless it refers back to a group.
 */
internal class Pattern(
  private val source: String,
  private val program: List<Op>,
  private val groups: Int,
  private val refersBack: Boolean,
) {
  private val slots = 2 * (groups + 1) + program.count { it is Op.Mark }

  fun matches(text: String): Boolean =
    if (refersBack) find(text) != null else span(text, 0, any = true) != null

  fun find(text: String, from: Int = 0): Match? {
    if (refersBack) {
      var at = from
      while (at <= text.length) {
        longest(text, at)?.let {
          return Match(text, it)
        }
        at += width(text, at)
      }
      return null
    }
    val span = span(text, from, any = false) ?: return null
    if (groups == 0) return Match(text, span)
    return Match(text, captured(text, span[0], span[1]))
  }

  /** Every match in [text], leaving out an empty one right after another, as sed and awk do. */
  fun findAll(text: String, from: Int = 0): Sequence<Match> = sequence {
    var end = -1
    var at = from
    while (at <= text.length) {
      val match = find(text, at) ?: break
      if (match.start != match.end || match.start != end) yield(match)
      end = match.end
      at = if (match.start == match.end) end + width(text, end) else end
    }
  }

  /** [text] with each match from the [from]th on, or only that one, replaced by [with]. */
  inline fun replaced(
    text: String,
    from: Int,
    all: Boolean,
    with: (Match) -> String,
  ): Pair<String, Int> {
    val out = StringBuilder()
    var end = 0
    var seen = 0
    var count = 0
    for (match in findAll(text)) {
      if (++seen < from) continue
      out.append(text, end, match.start).append(with(match))
      end = match.end
      count++
      if (!all) break
    }
    return if (count == 0) text to 0 else out.append(text, end, text.length).toString() to count
  }

  /**
   * The places in the program that a text read so far leads to, and where each one's match began.
   */
  private class Places(size: Int) {
    val ops = IntArray(size)
    val starts = IntArray(size)
    val seen = BooleanArray(size)
    var count = 0

    fun clear() {
      for (i in 0 until count) seen[ops[i]] = false
      count = 0
    }
  }

  /**
   * The first and longest match, or with [any] whichever is found first, by following all at once.
   */
  private fun span(text: String, from: Int, any: Boolean): IntArray? {
    var now = Places(program.size)
    var then = Places(program.size)
    val waiting = IntArray(program.size * 2 + 1)
    var start = -1
    var end = -1

    /** Adds [first] and what follows from it without reading. The first to a place began first. */
    fun add(to: Places, first: Int, began: Int, at: Int) {
      var count = 0
      waiting[count++] = first
      while (count > 0) {
        val place = waiting[--count]
        if (to.seen[place]) continue
        to.seen[place] = true
        to.ops[to.count] = place
        to.starts[to.count++] = began
        when (val op = program[place]) {
          is Op.Split -> {
            waiting[count++] = op.second
            waiting[count++] = op.first
          }
          is Op.Jump -> waiting[count++] = op.to
          is Op.Save,
          is Op.Mark,
          is Op.Moved -> waiting[count++] = place + 1
          is Op.Assert -> if (op.place.holds(text, at)) waiting[count++] = place + 1
          Op.End ->
            if (start < 0 || began < start || (began == start && at > end)) {
              start = began
              end = at
            }
          is Op.One,
          is Op.Back -> {}
        }
      }
    }

    var at = from
    while (true) {
      if (start < 0) add(now, 0, at, at)
      if (any && start >= 0) return intArrayOf(start, end)
      if (now.count == 0 || at >= text.length) {
        if (at >= text.length || start >= 0) break
      }
      val code = codeAt(text, at)
      val next = at + if (code > 0xffff) 2 else 1
      for (i in 0 until now.count) {
        val began = now.starts[i]
        if (start in 0 until began) continue
        val op = program[now.ops[i]]
        if (op is Op.One && code in op.set) add(then, now.ops[i] + 1, began, next)
      }
      now.clear()
      now = then.also { then = now }
      at = next
    }
    return if (start < 0) null else intArrayOf(start, end)
  }

  /** What to try next, with what to undo first. */
  private class Trail {
    private var kept = IntArray(192)
    private var count = 0

    fun push(place: Int, at: Int, old: Int) {
      if (count + 3 > kept.size) kept = kept.copyOf(kept.size * 2)
      kept[count++] = place
      kept[count++] = at
      kept[count++] = old
    }

    fun pop(into: IntArray): Boolean {
      if (count == 0) return false
      count -= 3
      kept.copyInto(into, 0, count, count + 3)
      return true
    }
  }

  /** The groups of the match from [start] to [end], trying each place at each character once. */
  private fun captured(text: String, start: Int, end: Int): IntArray {
    val width = end - start + 1
    val tried = LongArray(((program.size.toLong() * width + 63) / 64).toInt())
    return follow(
      text,
      start,
      first = { place, at ->
        val bit = place.toLong() * width + (at - start)
        val word = (bit / 64).toInt()
        val mask = 1L shl (bit % 64).toInt()
        (tried[word] and mask == 0L).also { tried[word] = tried[word] or mask }
      },
      ends = { at -> at == end },
      limit = end,
    ) ?: intArrayOf(start, end) + IntArray(2 * groups) { -1 }
  }

  /** The longest match from [start] of a pattern that refers back, which takes trying them all. */
  private fun longest(text: String, start: Int): IntArray? {
    var steps = 0
    var best: IntArray? = null
    follow(
      text,
      start,
      first = { _, _ ->
        if (++steps > MAX_STEPS) fail("pattern $source takes too long on a text this long")
        true
      },
      ends = { at -> at == text.length },
      limit = text.length,
      found = { if (it[1] > (best?.get(1) ?: -1)) best = it },
    )
    return best
  }

  /**
   * Follows the program from [start], the first way before the second, until a match [ends] where
   * it should. [first] says whether to go on from a place.
   */
  private inline fun follow(
    text: String,
    start: Int,
    first: (place: Int, at: Int) -> Boolean,
    ends: (Int) -> Boolean,
    limit: Int,
    found: (IntArray) -> Unit = {},
  ): IntArray? {
    val saved = IntArray(slots) { -1 }
    val trail = Trail()
    val top = IntArray(3)
    trail.push(0, start, 0)
    while (trail.pop(top)) {
      var place = top[0]
      var at = top[1]
      if (place < 0) {
        saved[-place - 1] = top[2]
        continue
      }
      while (first(place, at)) {
        when (val op = program[place]) {
          is Op.One -> {
            if (at >= limit) break
            val code = codeAt(text, at)
            if (code !in op.set) break
            at += if (code > 0xffff) 2 else 1
            place++
          }
          is Op.Split -> {
            trail.push(op.second, at, 0)
            place = op.first
          }
          is Op.Jump -> place = op.to
          is Op.Save,
          is Op.Mark -> {
            val slot = if (op is Op.Save) op.slot else 2 * (groups + 1) + (op as Op.Mark).number
            trail.push(-slot - 1, 0, saved[slot])
            saved[slot] = at
            place++
          }
          is Op.Moved -> {
            // A repeat of nothing would go on for ever.
            if (saved[2 * (groups + 1) + op.number] == at) break
            place++
          }
          is Op.Assert -> if (op.place.holds(text, at)) place++ else break
          is Op.Back -> {
            val from = saved[2 * op.group]
            val to = saved[2 * op.group + 1]
            if (to < 0) break
            if (!text.regionMatches(from, text, at, to - from, op.ignoreCase)) break
            at += to - from
            place++
          }
          Op.End -> {
            val result = saved.copyOf(2 * (groups + 1))
            result[0] = start
            result[1] = at
            found(result)
            if (ends(at)) return result
            break
          }
        }
      }
    }
    return null
  }

  private companion object {
    const val MAX_STEPS = 20_000_000
  }
}

/** The character at [at], both halves of it where it has two. */
private fun codeAt(text: String, at: Int): Int {
  val c = text[at]
  val low = if (c.isHighSurrogate()) text.getOrNull(at + 1) else null
  if (low == null || !low.isLowSurrogate()) return c.code
  return 0x10000 + ((c.code - 0xd800) shl 10) + (low.code - 0xdc00)
}

private fun width(text: String, at: Int): Int =
  if (at < text.length && codeAt(text, at) > 0xffff) 2 else 1

/** The characters one place in a pattern takes. */
internal class Characters(ignoreCase: Boolean, private val has: (Int) -> Boolean) {
  private val any: (Int) -> Boolean =
    if (!ignoreCase) has
    else
      { code ->
        has(code) ||
          (code <= 0xffff &&
            (has(code.toChar().lowercaseChar().code) || has(code.toChar().uppercaseChar().code)))
      }
  private val ascii = BooleanArray(128) { any(it) }

  operator fun contains(code: Int): Boolean = if (code < 128) ascii[code] else any(code)
}

/** A place that a pattern can ask for without reading anything. */
internal enum class Place(val holds: (text: String, at: Int) -> Boolean) {
  START({ _, at -> at == 0 }),
  END({ text, at -> at == text.length }),
  LINE_START({ text, at -> at == 0 || text[at - 1] == '\n' }),
  LINE_END({ text, at -> at == text.length || text[at] == '\n' }),
  EDGE({ text, at -> isWord(text, at - 1) != isWord(text, at) }),
  NO_EDGE({ text, at -> isWord(text, at - 1) == isWord(text, at) }),
  WORD_START({ text, at -> !isWord(text, at - 1) && isWord(text, at) }),
  WORD_END({ text, at -> isWord(text, at - 1) && !isWord(text, at) }),
}

private fun isWord(text: String, at: Int): Boolean = text.getOrNull(at)?.let(::isWord) == true

private fun isWord(c: Char): Boolean = c.isLetterOrDigit() || c == '_'

/** A step of a pattern's program; each goes on to the next, but for those that say where. */
internal sealed interface Op {
  class One(val set: Characters) : Op

  class Split(val first: Int, val second: Int) : Op

  class Jump(val to: Int) : Op

  class Save(val slot: Int) : Op

  /** Keeps where a repeat began, for [Moved] to ask whether it read anything. */
  class Mark(val number: Int) : Op

  class Moved(val number: Int) : Op

  class Assert(val place: Place) : Op

  class Back(val group: Int, val ignoreCase: Boolean) : Op

  data object End : Op
}

private sealed interface Node {
  class One(val set: Characters) : Node

  class Assert(val place: Place) : Node

  class All(val nodes: List<Node>) : Node

  class Either(val nodes: List<Node>) : Node

  /** [most] is null for no end of them. */
  class Repeat(val node: Node, val least: Int, val most: Int?) : Node

  class Group(val number: Int, val node: Node) : Node

  class Back(val group: Int, val ignoreCase: Boolean) : Node
}

private class Compiler(private val source: String) {
  private val ops = ArrayList<Op>()
  private var marks = 0

  fun program(node: Node): List<Op> {
    add(node)
    add(Op.End)
    return ops
  }

  private fun add(op: Op): Int {
    if (ops.size == MAX_OPS) fail("bad pattern $source: it repeats too much")
    ops += op
    return ops.size - 1
  }

  private fun add(node: Node) {
    when (node) {
      is Node.One -> add(Op.One(node.set))
      is Node.Assert -> add(Op.Assert(node.place))
      is Node.Back -> add(Op.Back(node.group, node.ignoreCase))
      is Node.All -> node.nodes.forEach(::add)
      is Node.Either -> either(node.nodes)
      is Node.Group -> {
        add(Op.Save(2 * node.number))
        add(node.node)
        add(Op.Save(2 * node.number + 1))
      }
      is Node.Repeat -> {
        repeat(node.least) { add(node.node) }
        if (node.most == null) {
          val split = add(Op.End)
          val mark = marks++
          add(Op.Mark(mark))
          add(node.node)
          add(Op.Moved(mark))
          add(Op.Jump(split))
          ops[split] = Op.Split(split + 1, ops.size)
        } else {
          val splits =
            List((node.most - node.least).coerceAtLeast(0)) {
              add(Op.End).also { add(node.node) }
            }
          for (split in splits) ops[split] = Op.Split(split + 1, ops.size)
        }
      }
    }
  }

  private fun either(nodes: List<Node>) {
    val jumps = ArrayList<Int>()
    for ((i, node) in nodes.withIndex()) {
      if (i == nodes.lastIndex) {
        add(node)
        break
      }
      val split = add(Op.End)
      add(node)
      jumps += add(Op.End)
      ops[split] = Op.Split(split + 1, ops.size)
    }
    for (jump in jumps) ops[jump] = Op.Jump(ops.size)
  }

  private companion object {
    const val MAX_OPS = 50_000
  }
}

private class PatternParser(
  private val source: String,
  private val syntax: Syntax,
  private val ignoreCase: Boolean,
  private val lines: Boolean,
) {
  private var at = 0
  private var depth = 0
  private val basic = syntax == Syntax.BASIC

  var groups = 0
    private set

  var refersBack = false
    private set

  fun parse(): Node = either()

  /** Whether [sign], which a basic pattern writes after a backslash, is next. */
  private fun sees(sign: Char): Boolean =
    if (basic) source.startsWith("\\$sign", at) else source.getOrNull(at) == sign

  private fun take(sign: Char): Boolean = sees(sign).also { if (it) at += if (basic) 2 else 1 }

  private fun either(): Node {
    val nodes = arrayListOf(all())
    while (take('|')) nodes += all()
    return nodes.singleOrNull() ?: Node.Either(nodes)
  }

  private fun all(): Node {
    val nodes = ArrayList<Node>()
    /** Whether the last of [nodes] can be repeated; an `^` cannot. */
    var repeats = false
    val from = at
    while (at < source.length && !sees('|')) {
      if (sees(')')) {
        if (depth > 0) break
        if (basic) fail("bad pattern $source: a group closes unopened")
      }
      val times = if (repeats) times() else null
      if (times != null) {
        nodes += Node.Repeat(nodes.removeLast(), times.first, times.second)
        continue
      }
      val node = one(first = at == from)
      nodes += node
      repeats = node !is Node.Assert
    }
    return nodes.singleOrNull() ?: Node.All(nodes)
  }

  private fun times(): Pair<Int, Int?>? {
    if (source[at] == '*') {
      at++
      return 0 to null
    }
    if (take('+')) return 1 to null
    if (take('?')) return 0 to 1
    if (!sees('{')) return null
    val close = if (basic) "\\}" else "}"
    val from = at + if (basic) 2 else 1
    val end = source.indexOf(close, from)
    val match = if (end < 0) null else COUNTS.matchEntire(source.substring(from, end))
    if (match == null || match.value.isEmpty()) {
      if (basic) fail("bad pattern $source: bad \\{")
      return null
    }
    at = end + close.length
    val (least, comma, most) = match.destructured
    val low = if (least.isEmpty()) 0 else count(least)
    val high = if (most.isNotEmpty()) count(most) else if (comma.isEmpty()) low else null
    if (high != null && high < low) fail("bad pattern $source: {$least,$most} is backwards")
    return low to high
  }

  private fun count(digits: String): Int =
    digits.toIntOrNull()?.takeIf { it <= MAX_TIMES }
      ?: fail("bad pattern $source: no more than $MAX_TIMES times")

  private fun one(first: Boolean): Node {
    if (take('(')) {
      val number = ++groups
      depth++
      val node = either()
      depth--
      if (!take(')')) fail("bad pattern $source: a group is not closed")
      return Node.Group(number, node)
    }
    val c = source[at++]
    return when {
      c == '\\' -> escaped()
      c == '[' -> bracket()
      c == '.' -> set { !lines || it != '\n'.code }
      c == '^' && (!basic || first) -> Node.Assert(if (lines) Place.LINE_START else Place.START)
      c == '$' && (!basic || at == source.length || sees(')') || sees('|')) ->
        Node.Assert(if (lines) Place.LINE_END else Place.END)
      else -> {
        at--
        val code = codeAt(source, at)
        at += if (code > 0xffff) 2 else 1
        literal(code)
      }
    }
  }

  private fun set(has: (Int) -> Boolean): Node = Node.One(Characters(ignoreCase, has))

  private fun literal(code: Int): Node = set { it == code }

  private fun escaped(): Node {
    numberHere()?.let {
      return literal(it.code)
    }
    val c = source.getOrNull(at++) ?: fail("bad pattern $source: it ends in \\")
    control(c)?.let {
      return literal(it.code)
    }
    return when {
      syntax != Syntax.AWK && c in '1'..'9' -> {
        val group = c.digitToInt()
        if (group > groups) fail("bad pattern $source: there is no group $c before \\$c")
        refersBack = true
        Node.Back(group, ignoreCase)
      }
      c == 'w' -> set(::isWord)
      c == 'W' -> set { !isWord(it) }
      c == 's' -> set(::isSpace)
      c == 'S' -> set { !isSpace(it) }
      c == 'B' -> Node.Assert(Place.NO_EDGE)
      c == if (syntax == Syntax.AWK) 'y' else 'b' -> Node.Assert(Place.EDGE)
      c == '<' -> Node.Assert(Place.WORD_START)
      c == '>' -> Node.Assert(Place.WORD_END)
      c == '`' -> Node.Assert(Place.START)
      c == '\'' -> Node.Assert(Place.END)
      else -> literal(c.code)
    }
  }

  /** The character of `\x41`, whose backslash was just read. */
  private fun numberHere(): Char? {
    val (c, end) = numbered(source, at, awk = syntax == Syntax.AWK) ?: return null
    at = end
    return c
  }

  private fun control(c: Char): Char? = if (c == 'b' && syntax == Syntax.AWK) '\b' else CONTROLS[c]

  private fun bracket(): Node {
    val inverted = source.getOrNull(at) == '^'
    if (inverted) at++
    val first = at
    val tests = ArrayList<(Int) -> Boolean>()
    while (true) {
      if (at >= source.length) fail("bad pattern $source: [ is not closed")
      if (source[at] == ']' && at > first) break
      if (source.startsWith("[:", at)) {
        val name = named(':')
        tests += CLASSES[name] ?: fail("bad pattern $source: no class is called $name")
        continue
      }
      val low = member()
      // A dash that is last is itself.
      if (source.getOrNull(at) == '-' && source.getOrNull(at + 1).let { it != null && it != ']' }) {
        at++
        val high = member()
        if (high < low) fail("bad pattern $source: a range in [] is backwards")
        tests += { it in low..high }
      } else tests += { it == low }
    }
    at++
    // Here an I is for what is in the bracket, before the ^ is.
    val within = Characters(ignoreCase) { code -> tests.any { it(code) } }
    return Node.One(Characters(false) { (it in within) != inverted })
  }

  /** What is between `[:` and `:]`, or the like. */
  private fun named(kind: Char): String {
    val end = source.indexOf("$kind]", at + 2)
    if (end < 0) fail("bad pattern $source: [$kind is not closed")
    return source.substring(at + 2, end).also { at = end + 2 }
  }

  private fun member(): Int {
    for (kind in ".=") {
      if (!source.startsWith("[$kind", at)) continue
      val name = named(kind)
      if (name.isEmpty() || name.length != width(name, 0)) fail("bad pattern $source: no $name")
      return codeAt(name, 0)
    }
    if (source[at] == '\\' && at + 1 < source.length) {
      at++
      numberHere()?.let {
        return it.code
      }
      control(source[at])?.let {
        at++
        return it.code
      }
      // Only awk's backslash is not itself here.
      if (syntax != Syntax.AWK) return '\\'.code
    }
    return codeAt(source, at).also { at += width(source, at) }
  }

  private companion object {
    const val MAX_TIMES = 32_767
    val COUNTS = Regex("""(\d*)(,?)(\d*)""")
    val CONTROLS =
      mapOf(
        'n' to '\n',
        't' to '\t',
        'r' to '\r',
        'f' to '\u000c',
        'v' to '\u000b',
        'a' to '\u0007',
      )

    /** What [test] says of a character that has no second half. */
    fun of(test: (Char) -> Boolean): (Int) -> Boolean = { it <= 0xffff && test(it.toChar()) }

    fun isWord(code: Int): Boolean = code <= 0xffff && isWord(code.toChar())

    fun isSpace(code: Int): Boolean = code <= 0xffff && code.toChar().isWhitespace()

    fun isVisible(code: Int): Boolean = code in 0x21..0x7e || code > 0xa0

    val CLASSES: Map<String, (Int) -> Boolean> =
      mapOf(
        "alpha" to of(Char::isLetter),
        "digit" to { it in '0'.code..'9'.code },
        "alnum" to of(Char::isLetterOrDigit),
        "upper" to of(Char::isUpperCase),
        "lower" to of(Char::isLowerCase),
        "space" to ::isSpace,
        "blank" to of { it == ' ' || it == '\t' },
        "punct" to { it in 0x21..0x7e && !it.toChar().isLetterOrDigit() },
        "print" to { it == ' '.code || isVisible(it) },
        "graph" to ::isVisible,
        "cntrl" to { it < 0x20 || it == 0x7f },
        "xdigit" to of { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' },
      )
  }
}
