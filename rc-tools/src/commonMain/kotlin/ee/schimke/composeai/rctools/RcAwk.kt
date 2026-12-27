package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.math.absoluteValue
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.truncate
import kotlin.random.Random
import kotlin.time.Clock
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

internal val RCAWK =
  Tool(
    "rcawk",
    "awk",
    "report on a document's operations, or change them, with a program",
    """
    usage: rcawk [-wi] [-F SEPARATOR] [-v NAME=VALUE]… PROGRAM [NAME=VALUE | FILE]…
           rcawk [-wi] [-F SEPARATOR] [-v NAME=VALUE]… -f PROGRAMFILE… [NAME=VALUE | FILE]…

      -w  write the document, with what the program set, instead of only what it printed
      -i  the same, into each file it came from
      -v  set a variable before the program starts      -F  what separates ${'$'}1, ${'$'}2 … (blanks)

    PROGRAM is awk's, POSIX and much of gawk's. A record is an operation: ${'$'}0 is the line rccat -q
    prints, and its fields are variables by their own names (text, fontSize, componentId …), which
    go before a variable of the program's. Setting one, or ${'$'}0, changes the operation. Also:

      op      the operation's name          NR      its line, as rccat -n numbers them
      size    its bytes                     depth   how many containers it is inside
      offset  where it starts               FIELDS  its fields as an array: for (f in FIELDS)

      drop       delete the operation, and with a container all that is in it
      value(id)  what an id holds           name(id)  the name an app binds it by
      uses(id)   how many operations read it

    A field that names another value reads as @42, which those three take too.

      rcawk '{ n[op] += size } END { for (k in n) print n[k], k | "sort -rn" }' card.rc
      rcawk -w 'op == "TextLayout" { fontSize *= 1.3 }' card.rc > large.rc
      rcawk -w 'name(id) == "USER:title" { text = "Hi" }' card.rc > filled.rc
    """,
  ) { args ->
    val options = Options.parse("wiv:F:f:", args)
    val sources = options.all('f').map { input(it).decodeToString() }
    val source =
      if (sources.isEmpty()) options.operands.firstOrNull() ?: fail("no program")
      else sources.joinToString("\n")
    val program = AwkParser(source).program()
    val operands = if (sources.isEmpty()) options.operands.drop(1) else options.operands
    val writes = 'w' in options || 'i' in options
    val awk = Awk(this, program, writes)
    awk.set("FS", Text(options['F']?.let { if (it == "t") "\t" else unescaped(it) } ?: " "))
    for (setting in options.all('v')) {
      if (!SETTING.matches(setting)) fail("-v takes NAME=VALUE")
      awk.setting(setting)
    }
    val files = operands.filter { !SETTING.matches(it) }.ifEmpty { listOf("-") }
    if ('w' in options && 'i' !in options && files.size > 1) {
      fail("one file at a time with -w, or -i to change each")
    }
    if ("ENVIRON" in source) awk.environment(environment)
    awk.arguments(listOf("rcawk") + operands)
    try {
      var written = 0
      awk.finished = { path, edited ->
        // BEGIN may have added to ARGV.
        if ('i' !in options && written++ > 0) fail("one file at a time with -w")
        writeEdited(options, path, edited)
      }
      awk.begin()
      // As awk's: a program that is all BEGIN reads nothing, but what its getline asks for.
      if (writes || program.rules.isNotEmpty() || program.end.isNotEmpty()) awk.rules()
      awk.end()
      if (writes) awk.finish()
    } finally {
      awk.closeAll()
    }
    awk.status
  }

private val SETTING = Regex("""[A-Za-z_]\w*=[\s\S]*""")

/** A value: a number, or text, which compares as a number when it was read from outside as one. */
internal sealed interface AwkValue {
  val number: Double
  val truth: Boolean
}

internal class Number(override val number: Double) : AwkValue {
  override val truth: Boolean
    get() = number != 0.0
}

internal class Text(val text: String, typed: Boolean = false) : AwkValue {
  override val number: Double
    get() = LEADING_NUMBER.find(text)?.value?.trim()?.toDoubleOrNull() ?: 0.0

  /** Whether this came from outside and looks like a number, so that it compares as one. */
  val numeric: Boolean = typed && LEADING_NUMBER.matchEntire(text.trim()) != null

  override val truth: Boolean
    get() = if (numeric) number != 0.0 else text.isNotEmpty()
}

/** A variable never set: zero, and the empty text. */
internal data object Unset : AwkValue {
  override val number = 0.0
  override val truth = false
}

private val LEADING_NUMBER = Regex("""^\s*[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?""")

private typealias AwkArray = LinkedHashMap<String, AwkValue>

/** Where a variable's value is, or its array; a parameter shares its argument's array. */
private class Cell(val of: Cell? = null) {
  var value: AwkValue = Unset
  private var own: AwkArray? = null

  val array: AwkArray?
    get() = own ?: of?.array

  fun array(name: String): AwkArray {
    array?.let {
      return it
    }
    if (value != Unset) fail("$name is a value, not an array")
    return (of?.array(name) ?: AwkArray()).also { own = it }
  }
}

/** What a statement ends with other than going on to the next. */
private enum class End {
  NEXT,
  NEXT_FILE,
  DROP,
  BREAK,
  CONTINUE,
  RETURN,
  EXIT,
}

private class Jump(val end: End) : RuntimeException()

/** Text a program reads by the record, as it comes: a file's, or a command's. */
private class Reading(private val from: Running) {
  private var text = ""
  private var at = 0
  private var ended = false

  /** The start of a character whose other bytes have not come yet. */
  private var part = ByteArray(0)

  fun close(): Int = from.stop()

  fun next(separator: String): String? {
    while (true) {
      if (separator.isEmpty()) while (text.getOrNull(at) == '\n') at++
      if (at >= text.length) {
        if (ended) return null
        more()
        continue
      }
      val match = separation(separator)
      // What comes next may end this record, or be more of what separates it from the next one.
      if (!ended && (match == null || separator.length != 1 && match.last + 1 == text.length)) {
        more()
        continue
      }
      val record = text.substring(at, match?.first ?: text.length)
      at = match?.let { it.last + 1 } ?: text.length
      // Only where blank lines separate is a last newline no part of what it ends.
      return if (match == null && separator.isEmpty()) record.removeSuffix("\n") else record
    }
  }

  private fun separation(separator: String): IntRange? =
    when {
      separator.isEmpty() -> Regex("\n{2,}").find(text, at)?.range
      separator.length == 1 -> text.indexOf(separator, at).let { if (it < 0) null else it..it }
      // One that matches nothing at all separates nothing.
      else ->
        posixPattern(separator, Syntax.AWK)
          .findAll(text, at)
          .firstOrNull { it.start < it.end }
          ?.let { it.start until it.end }
    }

  private fun more() {
    val read = from.read()
    ended = read == null
    val bytes = part + (read ?: ByteArray(0))
    val whole = if (ended) bytes.size else bytes.size - unfinished(bytes)
    text = text.substring(at) + bytes.decodeToString(0, whole)
    at = 0
    part = bytes.copyOfRange(whole, bytes.size)
  }

  /** How many of the last [bytes] begin a character that needs more than there are. */
  private fun unfinished(bytes: ByteArray): Int {
    for (count in 1..minOf(3, bytes.size)) {
      val byte = bytes[bytes.size - count].toInt() and 0xff
      if (byte and 0xc0 == 0x80) continue
      val needs = if (byte >= 0xf0) 4 else if (byte >= 0xe0) 3 else if (byte >= 0xc0) 2 else 1
      return if (needs > count) count else 0
    }
    return 0
  }
}

/** Text a program writes to a file or a command, kept until it is worth writing. */
private class Writing(val command: Boolean, var started: Boolean) {
  val text = StringBuilder()
  /** The command, once it has something to read. */
  var running: Fed? = null
}

internal class Awk(
  private val io: Io,
  private val program: AwkProgram,
  private val writes: Boolean,
) {
  private val globals = HashMap<String, Cell>()
  private var locals = emptyArray<Cell>()
  private var returned: AwkValue = Unset
  private val reading = HashMap<String, Reading>()
  private val writing = LinkedHashMap<String, Writing>()
  private val printed = StringBuilder()
  private var random = Random(0)
  private var seed = 0.0

  // The document being read, and what becomes of each of its operations.
  private var listing: Listing? = null
  private var path = ""
  /** Where in ARGV the last operand read is, and whether any of them was a document. */
  private var argument = 0
  private var opened = false
  /** Given each document as it is left, with its path, when the program is to write them. */
  var finished: (String, RcDocument) -> Unit = { _, _ -> }
  private var header: JsonObject? = null
  private var kept = arrayOfNulls<RcOperation>(0)
  private var next = 1
  private var symbols = emptyMap<Int, Symbol>()
  private var left = false

  // The operation a rule is running for: its line, with what the program has set in it.
  private var line = 0
  private var current: JsonObject? = null
  private var changed = false
  /** `$0`, once something asks for it, or sets it. */
  private var record: String? = null
  private var columns: MutableList<String>? = null
  /** What FS was when the record was read, which is what its columns are split by. */
  private var separator = " "
  /** What is wrong with a `$0` the program set, which matters once it is to be written. */
  private var broken: ToolFailure? = null

  var exited = false
    private set

  var status = 0
    private set

  init {
    for ((name, value) in
      listOf("OFS" to " ", "ORS" to "\n", "RS" to "\n", "SUBSEP" to "\u001c")) set(
      name,
      Text(value),
    )
    for (name in listOf("NR", "FNR")) set(name, Number(0.0))
    set("CONVFMT", Text("%.6g"))
    set("OFMT", Text("%.6g"))
  }

  fun set(name: String, value: AwkValue) {
    global(name).value = value
  }

  fun setting(text: String) =
    set(text.substringBefore('='), Text(unescaped(text.substringAfter('=')), typed = true))

  fun environment(all: Map<String, String>) {
    val array = global("ENVIRON").array("ENVIRON")
    for ((name, value) in all) array[name] = Text(value, typed = true)
  }

  fun arguments(all: List<String>) {
    set("ARGC", Number(all.size.toDouble()))
    val array = global("ARGV").array("ARGV")
    all.forEachIndexed { i, it -> array[i.toString()] = Text(it, typed = true) }
  }

  private fun global(name: String): Cell = globals.getOrPut(name) { Cell() }

  private fun variable(name: String): String = text(global(name).value)

  // Running the program.

  fun begin() {
    for (statement in program.begin) {
      when (val end = run { execute(statement) }) {
        null -> {}
        End.EXIT -> {
          exited = true
          return
        }
        else -> misplaced(end, "in BEGIN")
      }
    }
  }

  fun end() {
    // As awk's: exit skips the operations left, not END, which still has the last record.
    for (statement in program.end) {
      when (val end = run { execute(statement) }) {
        null -> {}
        End.EXIT -> return
        else -> misplaced(end, "in END")
      }
    }
  }

  private fun misplaced(end: End, where: String): Nothing =
    fail("${end.name.lowercase().replace("_", "")} $where")

  private inline fun run(block: () -> End?): End? =
    try {
      block()
    } catch (jump: Jump) {
      jump.end
    }

  /**
   * The next document that ARGV names, as the program may have changed it, taking the settings on
   * the way. With none at all it is standard input.
   */
  private fun operand(): String? {
    while (++argument < global("ARGC").value.number) {
      val given = global("ARGV").array("ARGV")[argument.toString()]?.let { text(it) }
      if (given.isNullOrEmpty()) continue
      if (!SETTING.matches(given)) return given
      setting(given)
    }
    return if (opened) null else "-"
  }

  /** Goes on to the next document, if there is one. */
  private fun open(): Boolean {
    // END still has the last operation of the last document, and may change it.
    val operand = operand() ?: return false
    finish()
    opened = true
    val from = io.listing(operand)
    path = operand
    listing = from
    left = false
    header = from.lines[0]
    kept = Array(from.count) { if (it == 0) null else from.document.operations[it - 1] }
    next = 1
    line = 0
    symbols = emptyMap()
    set("FILENAME", Text(operand))
    set("FNR", Number(0.0))
    return true
  }

  /** Gives away the document in hand as the program leaves it. */
  fun finish() {
    commit()
    val from = listing ?: return
    if (left) return
    left = true
    if (!writes) return
    val top = header!!
    val was = from.document.header
    val operations = kept.filterNotNull()
    // An assignment to $0 can make another operation of what begins or ends a container.
    if (isNested(from.document.operations) && !isNested(operations)) {
      fail("$path: the result has a container that nothing ends, or a ContainerEnd too many")
    }
    finished(path, RcDocument(if (top == from.lines[0]) was else readHeader(top), operations))
  }

  /** Runs the rules for every operation of every document. */
  fun rules() {
    while (!exited && advance()) {
      val end = run {
        var end: End? = null
        for (rule in program.rules) {
          if (selects(rule)) end = act(rule)
          if (end != null) break
        }
        end
      }
      when (end) {
        null,
        End.NEXT -> commit()
        End.NEXT_FILE -> {
          commit()
          next = listing!!.count + 1
        }
        End.DROP -> drop()
        End.EXIT -> {
          commit()
          exited = true
        }
        else -> misplaced(end, "outside a loop or a function")
      }
    }
    // After an exit in BEGIN there is still a document to write.
    if (writes && listing == null) open()
  }

  /** Goes on to the next operation, if there is one. */
  private fun advance(): Boolean {
    if (!more()) return false
    val from = listing!!
    line = next++
    current = from.lines[line - 1]
    changed = false
    record = null
    columns = null
    separator = variable("FS")
    broken = null
    count()
    return true
  }

  /** Whether there is an operation to read, in this document or one after it. */
  private fun more(): Boolean {
    while (next > (listing?.count ?: 0)) if (!open()) return false
    return true
  }

  private fun count() {
    for (name in listOf("NR", "FNR")) set(name, Number(global(name).value.number + 1))
  }

  /** Keeps what the program made of the operation. */
  private fun commit() {
    if (!changed || !writes || line == 0) return
    broken?.let { throw it }
    val json = current ?: return
    // One that was dropped stays so, though END has it.
    if (line == 1) header = json else if (kept[line - 1] != null) kept[line - 1] = operationOf(json)
    changed = false
  }

  private fun drop() {
    if (line == 1) fail("the header cannot be dropped")
    val from = listing ?: return
    if (line == 0) return
    // A ContainerEnd goes with its container, never alone.
    if (from.document.operations[line - 2].closes) return
    val last = from.end(line)
    for (at in line..last) kept[at - 1] = null
    next = maxOf(next, last + 1)
    changed = false
  }

  private fun selects(rule: Rule): Boolean {
    val from = rule.from ?: return true
    if (rule.to == null) return evaluate(from).truth
    if (!rule.active && !evaluate(from).truth) return false
    rule.active = !evaluate(rule.to).truth
    return true
  }

  private fun act(rule: Rule): End? {
    if (rule.action != null) return execute(rule.action)
    out(record() + variable("ORS"))
    return null
  }

  private fun execute(statement: Statement): End? {
    when (statement) {
      is Statement.Do -> evaluate(statement.expression)
      is Statement.Print -> print(statement)
      is Statement.If ->
        return if (evaluate(statement.test).truth) execute(statement.yes)
        else statement.no?.let(::execute)
      is Statement.While ->
        while (evaluate(statement.test).truth) {
          val end = execute(statement.body)
          if (end == End.BREAK) break
          if (end != null && end != End.CONTINUE) return end
        }
      is Statement.DoWhile ->
        do {
          val end = execute(statement.body)
          if (end == End.BREAK) break
          if (end != null && end != End.CONTINUE) return end
        } while (evaluate(statement.test).truth)
      is Statement.For -> {
        statement.first?.let(::execute)
        while (statement.test == null || evaluate(statement.test).truth) {
          val end = execute(statement.body)
          if (end == End.BREAK) break
          if (end != null && end != End.CONTINUE) return end
          statement.next?.let(::execute)
        }
      }
      is Statement.ForIn ->
        for (key in keys(statement.array)) {
          assign(statement.into, Text(key, typed = true))
          val end = execute(statement.body)
          if (end == End.BREAK) break
          if (end != null && end != End.CONTINUE) return end
        }
      is Statement.Switch -> {
        val value = evaluate(statement.value)
        val from =
          statement.cases
            .indexOfFirst { it.match != null && matches(value, it.match) }
            .takeIf {
              it >= 0
            } ?: statement.cases.indexOfFirst { it.match == null }
        if (from < 0) return null
        for (case in statement.cases.drop(from)) {
          val end = execute(case.body)
          if (end == End.BREAK) break
          if (end != null) return end
        }
      }
      is Statement.Delete -> {
        if (isFields(statement.array)) fail("a field cannot be deleted: drop deletes the operation")
        val array = array(statement.array)
        if (statement.keys == null) array.clear() else array.remove(key(statement.keys))
      }
      is Statement.Block ->
        for (each in statement.statements) execute(each)?.let {
          return it
        }
      is Statement.Exit -> {
        statement.status?.let { status = evaluate(it).number.toInt() and 0xff }
        return End.EXIT
      }
      is Statement.Return -> {
        returned = statement.value?.let(::evaluate) ?: Unset
        return End.RETURN
      }
      Statement.Next -> return End.NEXT
      Statement.NextFile -> return End.NEXT_FILE
      Statement.Drop -> return End.DROP
      Statement.Break -> return End.BREAK
      Statement.Continue -> return End.CONTINUE
    }
    return null
  }

  private fun evaluate(e: Expr): AwkValue =
    when (e) {
      is Expr.Constant -> e.value
      is Expr.Pattern -> truth(pattern(e).matches(record()))
      is Expr.Local -> locals[e.at].let { if (it.array != null) isArray(e.name) else it.value }
      is Expr.Variable -> read(e.name)
      is Expr.Column -> column(evaluate(e.number).number.toInt())
      is Expr.Element ->
        if (isFields(e.array)) field(key(e.keys)) ?: Unset
        // As awk's: asking for an element makes it.
        else array(e.array).getOrPut(key(e.keys)) { Unset }
      is Expr.Group -> fail("a list in parentheses is only for in and print")
      is Expr.In -> {
        val key = key(e.keys)
        truth(if (isFields(e.array)) field(key) != null else key in array(e.array))
      }
      is Expr.Assign -> {
        val value = evaluate(e.value)
        val target = resolved(e.target)
        val new =
          if (e.operator == "=") value
          else Number(arithmetic(e.operator.dropLast(1), number(target), value.number))
        assign(target, new)
        new
      }
      is Expr.Step -> {
        val target = resolved(e.target)
        val old = number(target)
        val new = Number(old + e.by)
        assign(target, new)
        if (e.before) new else Number(old)
      }
      is Expr.Unary ->
        when (e.operator) {
          "()" -> evaluate(e.value)
          "!" -> truth(!evaluate(e.value).truth)
          "-" -> Number(-evaluate(e.value).number)
          else -> Number(evaluate(e.value).number)
        }
      is Expr.Binary -> binary(e)
      is Expr.Match -> {
        val text = text(evaluate(e.value))
        truth(pattern(e.pattern).matches(text) != e.inverted)
      }
      is Expr.Choice -> evaluate(if (evaluate(e.test).truth) e.yes else e.no)
      is Expr.Builtin -> builtin(e)
      is Expr.Call -> call(e)
      is Expr.Getline -> getline(e)
    }

  /** Whether a switch on [value] takes the case [match]. */
  private fun matches(value: AwkValue, match: Expr): Boolean {
    if (match is Expr.Pattern) return pattern(match).matches(text(value))
    val constant = evaluate(match)
    return isNumber(value) == isNumber(constant) && compare(value, constant) == 0
  }

  private fun isArray(name: String): Nothing = fail("$name is an array, not a value")

  private fun call(e: Expr.Call): AwkValue {
    val function = program.functions.getValue(e.name)
    if (depth == MAX_CALLS) fail("${e.name} calls itself without end")
    val given =
      Array(function.parameters.size) { at ->
        val argument = e.arguments.getOrNull(at) ?: return@Array Cell()
        val from =
          when (argument) {
            is Expr.Local -> locals[argument.at]
            is Expr.Variable -> if (field(argument.name) == null) globals[argument.name] else null
            else -> null
          }
        when {
          from?.array != null -> Cell(from)
          // One never set may turn out to be an array inside.
          argument is Expr.Variable && from == null && field(argument.name) == null ->
            Cell(global(argument.name)).apply { value = read(argument.name) }
          from != null && from.value == Unset -> Cell(from)
          else -> Cell().apply { value = evaluate(argument) }
        }
      }
    val outside = locals
    locals = given
    returned = Unset
    depth++
    try {
      val end = execute(function.body)
      if (end != null && end != End.RETURN) throw Jump(end)
      return returned.also { returned = Unset }
    } finally {
      depth--
      locals = outside
    }
  }

  private var depth = 0

  private fun keys(array: Expr): List<String> =
    if (isFields(array)) current?.keys.orEmpty().filter { it != "op" }
    else array(array).keys.toList()

  private fun isFields(array: Expr) = array is Expr.Variable && array.name == "FIELDS"

  private fun array(e: Expr): AwkArray =
    when (e) {
      is Expr.Local -> locals[e.at].array(e.name)
      is Expr.Variable -> global(e.name).array(e.name)
      else -> fail("not an array")
    }

  private fun key(keys: List<Expr>): String =
    if (keys.size == 1) text(evaluate(keys[0]))
    else keys.joinToString(variable("SUBSEP")) { text(evaluate(it)) }

  // The record: its line, its columns, and the operation's own fields.

  private fun record(): String =
    record ?: (current?.let { describe(it) } ?: "").also { record = it }

  private fun columns(): MutableList<String> =
    columns ?: split(record(), separator).toMutableList().also { columns = it }

  private fun column(number: Int): AwkValue =
    when {
      number < 0 -> fail("there is no column $number")
      number == 0 -> Text(record(), typed = true)
      else -> columns().getOrNull(number - 1)?.let { Text(it, typed = true) } ?: Unset
    }

  private fun setRecord(text: String) {
    record = text
    columns = null
    separator = variable("FS")
    val from = listing ?: return
    if (line == 0) return
    changed = true
    broken = null
    try {
      current = fieldsIn(text, from.lines[line - 1])
    } catch (e: ToolFailure) {
      // A report may do as it likes with $0; only a document needs it to be an operation.
      broken = e
    }
  }

  private fun setColumn(number: Int, text: String) {
    if (number < 0) fail("there is no column $number")
    if (number == 0) return setRecord(text)
    val all = columns()
    while (all.size < number) all += ""
    all[number - 1] = text
    setRecord(all.joinToString(variable("OFS")))
    columns = all
  }

  private fun setCount(count: Int) {
    val all = columns()
    while (all.size < count) all += ""
    while (all.size > count) all.removeAt(all.size - 1)
    setRecord(all.joinToString(variable("OFS")))
    columns = all
  }

  private fun field(name: String): AwkValue? =
    current?.get(name)?.let { json ->
      when {
        json !is JsonPrimitive -> Text(json.toString())
        json.isString ->
          if (name in byteFields[current?.op].orEmpty()) {
            val shown =
              describe(JsonObject(mapOf("op" to current!!.getValue("op"), name to json)))
                .substringAfter('=')
            // The address of an image is text like any other, and needs no quotes here.
            if (shown.startsWith('"')) Text(Json.parseToJsonElement(shown).string(), typed = true)
            else Text(shown)
          } else Text(json.content, typed = true)
        json.content == "true" -> Number(1.0)
        json.content == "false" || json.content == "null" -> Number(0.0)
        else -> Number(json.content.toDouble())
      }
    }

  private fun read(name: String): AwkValue {
    field(name)?.let {
      return it
    }
    if (name == "NF") return Number(columns().size.toDouble())
    val from = listing
    if (from != null && line > 0 && name in OWN) {
      return Number(
        when (name) {
          "size" -> from.size(line)
          "offset" -> from.offset(line)
          else -> from.depths[line - 1]
        }.toDouble(),
      )
    }
    if (name == "FIELDS") isArray(name)
    val cell = globals[name] ?: return Unset
    return if (cell.array != null) isArray(name) else cell.value
  }

  /** [target] with its subscript or column found, for what both reads and sets it. */
  private fun resolved(target: Expr.Target): Expr.Target =
    when (target) {
      is Expr.Column -> Expr.Column(Expr.Constant(evaluate(target.number)))
      is Expr.Element -> Expr.Element(target.array, listOf(Expr.Constant(Text(key(target.keys)))))
      is Expr.Variable,
      is Expr.Local -> target
    }

  private fun assign(target: Expr.Target, value: AwkValue) {
    when (target) {
      is Expr.Local ->
        locals[target.at].let { if (it.array != null) isArray(target.name) else it.value = value }
      is Expr.Column -> setColumn(evaluate(target.number).number.toInt(), text(value))
      is Expr.Element ->
        if (isFields(target.array)) {
          val name = key(target.keys)
          if (field(name) == null) fail("${current?.op ?: "there"} has no field $name")
          setField(name, value)
        } else array(target.array)[key(target.keys)] = value
      is Expr.Variable ->
        when {
          current?.containsKey(target.name) == true -> setField(target.name, value)
          target.name == "NF" -> setCount(value.number.toInt())
          target.name in OWN -> fail("${target.name} cannot be set")
          globals[target.name]?.array != null -> isArray(target.name)
          else -> set(target.name, value)
        }
    }
  }

  private fun setField(name: String, value: AwkValue) {
    val json = current ?: return
    if (name == "op") fail("op cannot be set: set \$0 to another operation")
    val old = json.getValue(name)
    val new =
      if (name in byteFields[json.op].orEmpty())
        text(value).let { bytes ->
          val shown = if (ADDRESS.matches(bytes)) quoted(bytes) else bytes
          fieldsIn("${json.op} $name=$shown", json).getValue(name)
        }
      else written(old, value)
    if (new == old) return
    current = JsonObject(json + (name to new))
    changed = true
    record = null
    columns = null
  }

  /**
   * [value] as a field that held [old] keeps it: a number where numbers go, text where text does.
   */
  private fun written(old: JsonElement, value: AwkValue): JsonElement =
    when {
      // A list, written as rccat shows it.
      old !is JsonPrimitive ->
        try {
          Json.parseToJsonElement(text(value))
        } catch (_: SerializationException) {
          fail("not a list as rccat shows one: ${text(value)}")
        }
      old.content == "true" || old.content == "false" -> JsonPrimitive(value.truth)
      isNumber(value) && value != Unset && !(old.isString && isWords(old)) -> {
        val number = value.number
        if (number == truncate(number) && number.absoluteValue < 1e15)
          JsonPrimitive(number.toLong())
        else JsonPrimitive(number.toFloat())
      }
      else -> JsonPrimitive(text(value))
    }

  /**
   * Whether a field's text is a person's, rather than a reference a number could take the place of.
   */
  private fun isWords(old: JsonPrimitive): Boolean {
    val json = current ?: return false
    return textFields[json.op].orEmpty().any { json[it] === old }
  }

  // Values.

  /** [value] as text: a whole number without a point, and any other as CONVFMT says. */
  private fun text(value: AwkValue, format: String = "CONVFMT"): String =
    when (value) {
      is Text -> value.text
      Unset -> ""
      is Number -> {
        val number = value.number
        if (number.isNaN() || number.isInfinite())
          if (number.isNaN()) "nan" else if (number > 0) "+inf" else "-inf"
        else if (number == truncate(number))
          decimals(number, 'f', 0).let { if (it == "-0") "0" else it }
        else format(variable(format), listOf(value), ::text)
      }
    }

  /** A field that is a reference has no number of its own, and doing sums on one is a mistake. */
  private fun number(target: Expr.Target): Double {
    val value = evaluate(target)
    val name = (target as? Expr.Variable)?.name
    if (name != null && value is Text && !value.numeric && current?.containsKey(name) == true) {
      fail(
        "${current?.op} $name is ${value.text}, not a number: test it first, as in $name !~ /^@/",
      )
    }
    return value.number
  }

  private fun binary(e: Expr.Binary): AwkValue {
    when (e.operator) {
      "&&" -> return truth(evaluate(e.left).truth && evaluate(e.right).truth)
      "||" -> return truth(evaluate(e.left).truth || evaluate(e.right).truth)
    }
    val left = evaluate(e.left)
    val right = evaluate(e.right)
    return when (e.operator) {
      " " -> Text(text(left) + text(right))
      "==" -> truth(compare(left, right) == 0)
      "!=" -> truth(compare(left, right) != 0)
      "<" -> truth(compare(left, right) < 0)
      "<=" -> truth(compare(left, right) <= 0)
      ">" -> truth(compare(left, right) > 0)
      ">=" -> truth(compare(left, right) >= 0)
      else -> Number(arithmetic(e.operator, left.number, right.number))
    }
  }

  private fun arithmetic(operator: String, left: Double, right: Double): Double =
    when (operator) {
      "+" -> left + right
      "-" -> left - right
      "*" -> left * right
      "/" -> if (right == 0.0) fail("division by zero") else left / right
      "%" -> if (right == 0.0) fail("division by zero") else left % right
      "^" -> left.pow(right)
      else -> fail("no operator $operator")
    }

  private fun compare(left: AwkValue, right: AwkValue): Int =
    if (isNumber(left) && isNumber(right)) {
      // Unlike compareTo, which has -0.0 below 0.0.
      if (left.number < right.number) -1 else if (left.number > right.number) 1 else 0
    } else if (ignoresCase) text(left).lowercase().compareTo(text(right).lowercase())
    else text(left).compareTo(text(right))

  private fun isNumber(value: AwkValue): Boolean =
    value is Number || value == Unset || (value is Text && value.numeric)

  private fun truth(value: Boolean): AwkValue = Number(if (value) 1.0 else 0.0)

  private fun pattern(e: Expr): Pattern =
    when {
      e !is Expr.Pattern -> ready(text(evaluate(e)))
      ignoresCase -> ready(e.source)
      else -> e.ready
    }

  private fun ready(source: String) = posixPattern(source, Syntax.AWK, ignoresCase)

  /** As gawk's: patterns, comparisons and index() then take a letter for its capital. */
  private val ignoresCase: Boolean
    get() = globals["IGNORECASE"]?.value?.truth == true

  private fun split(text: String, separator: String): List<String> =
    when {
      text.isEmpty() -> emptyList()
      separator == " " -> text.trim().split(BLANKS).filter { it.isNotEmpty() }
      separator.isEmpty() -> text.map { it.toString() }
      separator.length == 1 && separator != "\\" -> text.split(separator)
      else -> ready(separator).let { by -> pieces(text, by) }
    }

  private fun pieces(text: String, by: Pattern): List<String> {
    if (text.isEmpty()) return emptyList()
    val found = ArrayList<String>()
    var from = 0
    for (match in by.findAll(text)) {
      if (match.value.isEmpty()) continue
      found += text.substring(from, match.start)
      from = match.end
    }
    return found + text.substring(from)
  }

  // Reading and writing.

  private fun out(text: String) {
    printed.append(text)
    if (printed.length > BUFFER) flush()
  }

  private fun flush() {
    if (printed.isEmpty()) return
    val text = printed.toString()
    printed.clear()
    if (writes) io.error(text) else io.print(text)
  }

  private fun print(statement: Statement.Print) {
    val values = statement.values.map(::evaluate)
    val text =
      if (statement.format) format(text(values[0]), values.drop(1), ::text)
      else {
        val line =
          if (values.isEmpty()) record()
          else values.joinToString(variable("OFS")) { text(it, "OFMT") }
        line + variable("ORS")
      }
    val to = statement.to?.let { text(evaluate(it)) }
    when (to) {
      null,
      "-",
      "/dev/stdout" -> out(text)
      "/dev/stderr" -> io.error(text)
      else -> {
        val command = statement.how == "|"
        if (to.isEmpty()) fail("print to a file with no name")
        val writing = writing.getOrPut(to) { Writing(command, started = statement.how == ">>") }
        writing.text.append(text)
        if (writing.text.length > BUFFER) write(to, writing)
      }
    }
  }

  private fun write(path: String, writing: Writing) {
    val bytes = writing.text.toString().encodeToByteArray()
    if (writing.command) {
      if (writing.running == null) {
        flush()
        // Standard output is the document's when that is written.
        writing.running = io.feed(if (writes) "{ $path\n} >&2" else path)
      }
      writing.running?.write(bytes)
    } else if (writing.started) io.appendFile(path, bytes) else io.writeFile(path, bytes)
    writing.started = true
    writing.text.clear()
  }

  private fun close(name: String): Int {
    val read = reading.remove(name)?.close()
    val written = writing.remove(name) ?: return read ?: -1
    flush()
    write(name, written)
    return written.running?.stop() ?: 0
  }

  fun closeAll() {
    (writing.keys + reading.keys).forEach(::close)
    flush()
  }

  /** What other programs may look at is written before they do. */
  private fun settle() {
    flush()
    for ((path, each) in writing) if (each.text.isNotEmpty() || !each.command) write(path, each)
  }

  private fun getline(e: Expr.Getline): AwkValue {
    if (e.from == null) {
      if (e.into == null) {
        commit()
        return truth(advance())
      }
      // The operation in hand is done with before the document it is in.
      if (next > (listing?.count ?: 0)) commit()
      if (!more()) return truth(false)
      val text = describe(listing!!.lines[next++ - 1])
      count()
      assign(e.into, Text(text, typed = true))
      return truth(true)
    }
    val name = text(evaluate(e.from))
    val source =
      reading[name]
        ?: if (e.command) {
          settle()
          Reading(io.start(name)).also { reading[name] = it }
        } else {
          settle()
          var bytes = if (name == "-") null else io.readFile(name) ?: return Number(-1.0)
          val all =
            object : Running {
              override fun read() = if (name == "-") io.read() else bytes.also { bytes = null }

              override fun stop() = 0
            }
          Reading(all).also { reading[name] = it }
        }
    val text = source.next(variable("RS")) ?: return truth(false)
    if (e.into == null) setRecord(text) else assign(e.into, Text(text, typed = true))
    return truth(true)
  }

  // Functions.

  private fun id(value: AwkValue): Int = text(value).removePrefix("@").toIntOrNull() ?: -1

  private fun symbol(id: Int): Symbol? {
    val from = listing ?: return null
    if (symbols.isEmpty()) symbols = symbols(from).associateBy { it.id }
    return symbols[id]
  }

  private fun builtin(e: Expr.Builtin): AwkValue {
    val given = e.arguments
    fun argument(at: Int): AwkValue =
      evaluate(given.getOrNull(at) ?: fail("${e.name} needs ${plural(at + 1, "argument")}"))
    fun words(at: Int): String = text(argument(at))
    fun number(at: Int): Double = argument(at).number
    fun bits(at: Int): Long = number(at).toLong()
    fun bitwise(join: (Long, Long) -> Long): AwkValue =
      Number(
        given.indices.map(::bits).reduceOrNull(join)?.toDouble()
          ?: fail("${e.name} needs 2 arguments"),
      )
    return when (e.name) {
      "length" -> {
        val of = given.firstOrNull()
        val array =
          when {
            of == null -> null
            isFields(of) -> return Number(keys(of).size.toDouble())
            of is Expr.Local -> locals[of.at].array
            of is Expr.Variable -> if (field(of.name) == null) globals[of.name]?.array else null
            else -> null
          }
        Number((array?.size ?: (if (of == null) record() else words(0)).length).toDouble())
      }
      "substr" -> {
        val text = words(0)
        val start = truncate(number(1)).coerceIn(1.0, text.length + 1.0)
        val to = if (given.size > 2) start + truncate(number(2)) else Double.MAX_VALUE
        val end = to.coerceIn(start, text.length + 1.0)
        Text(text.substring(start.toInt() - 1, end.toInt() - 1))
      }
      "index" -> Number(words(0).indexOf(words(1), ignoreCase = ignoresCase) + 1.0)
      "toupper" -> Text(words(0).uppercase())
      "tolower" -> Text(words(0).lowercase())
      "sprintf" -> Text(format(words(0), given.drop(1).map(::evaluate), ::text))
      "split" -> {
        val text = words(0)
        val by = given.getOrNull(2)
        val parts =
          if (by is Expr.Pattern) pieces(text, pattern(by))
          else split(text, if (by == null) variable("FS") else words(2))
        val array = array(given.getOrNull(1) ?: fail("split needs an array"))
        array.clear()
        parts.forEachIndexed { i, part -> array[(i + 1).toString()] = Text(part, typed = true) }
        Number(parts.size.toDouble())
      }
      "sub",
      "gsub" -> {
        val pattern = pattern(given.getOrNull(0) ?: fail("${e.name} needs a pattern"))
        val by = words(1)
        val target =
          if (given.size < 3) Expr.Column(Expr.Constant(Number(0.0)))
          else resolved(given[2] as? Expr.Target ?: fail("${e.name} cannot change that"))
        val text = text(evaluate(target))
        val (new, count) =
          pattern.replaced(text, 1, e.name == "gsub") { inserted(by, it, groups = false) }
        if (count > 0) assign(target, Text(new))
        Number(count.toDouble())
      }
      "gensub" -> {
        val pattern = pattern(given.getOrNull(0) ?: fail("gensub needs a pattern"))
        val by = words(1)
        val how = words(2)
        val all = how.startsWith("g", ignoreCase = true)
        val from = if (all) 1 else (how.toDoubleOrNull()?.toInt() ?: 1).coerceAtLeast(1)
        val text = if (given.size > 3) words(3) else record()
        Text(pattern.replaced(text, from, all) { inserted(by, it, groups = true) }.first)
      }
      "match" -> {
        val match = pattern(given.getOrNull(1) ?: fail("match needs a pattern")).find(words(0))
        val start = match?.let { it.start + 1.0 } ?: 0.0
        set("RSTART", Number(start))
        set("RLENGTH", Number(match?.value?.length?.toDouble() ?: -1.0))
        given.getOrNull(2)?.let { into ->
          val array = array(into)
          array.clear()
          for (i in 0 until (match?.groups ?: 0)) {
            val group = match?.group(i) ?: continue
            array[i.toString()] = Text(group, typed = true)
            val from = match.start(i)
            array[i.toString() + variable("SUBSEP") + "start"] = Number(from + 1.0)
            array[i.toString() + variable("SUBSEP") + "length"] = Number(group.length.toDouble())
          }
        }
        Number(start)
      }
      "int" -> Number(truncate(number(0)))
      "sqrt" -> Number(sqrt(number(0)))
      "exp" -> Number(exp(number(0)))
      "log" -> Number(ln(number(0)))
      "sin" -> Number(sin(number(0)))
      "cos" -> Number(cos(number(0)))
      "atan2" -> Number(atan2(number(0), number(1)))
      "rand" -> Number(random.nextDouble())
      "srand" -> {
        val before = seed
        seed = if (given.isEmpty()) Clock.System.now().epochSeconds.toDouble() else number(0)
        random = Random(seed.toLong())
        Number(before)
      }
      "systime" -> Number(Clock.System.now().epochSeconds.toDouble())
      "and" -> bitwise(Long::and)
      "or" -> bitwise(Long::or)
      "xor" -> bitwise(Long::xor)
      "lshift" -> Number((bits(0) shl bits(1).toInt()).toDouble())
      "rshift" -> Number((bits(0) ushr bits(1).toInt()).toDouble())
      "compl" -> Number((bits(0).inv() and 0x1fffffffffffffL).toDouble())
      "strtonum" -> {
        val text = words(0).trim()
        Number(
          when {
            text.startsWith("0x", ignoreCase = true) ->
              text.drop(2).takeWhile { it.digitToIntOrNull(16) != null }.toLongOrNull(16)
            text.startsWith("0") && text.length > 1 && text.all { it in '0'..'7' } -> text.toLong(8)
            else -> null
          }?.toDouble() ?: Text(text).number,
        )
      }
      "asort",
      "asorti" -> {
        val from = array(given.getOrNull(0) ?: fail("${e.name} needs an array"))
        val sorted: List<AwkValue> =
          if (e.name == "asorti") from.keys.sorted().map { Text(it, typed = true) }
          // As gawk's: numbers go before text.
          else
            from.values.sortedWith { a, b ->
              val first = isNumber(a)
              if (first == isNumber(b)) compare(a, b) else if (first) -1 else 1
            }
        val into = given.getOrNull(1)?.let(::array) ?: from
        into.clear()
        sorted.forEachIndexed { i, value -> into[(i + 1).toString()] = value }
        Number(sorted.size.toDouble())
      }
      "system" -> {
        settle()
        val (output, status) = io.shell(words(0))
        out(output.decodeToString())
        Number(status.toDouble())
      }
      "close" -> Number(close(words(0)).toDouble())
      "fflush" -> {
        settle()
        Number(0.0)
      }
      "value" -> {
        val id = id(argument(0))
        val from = listing
        val line = from?.definitions?.get(id)?.last()
        val json = line?.let { from.lines[it - 1] }
        val field = json?.let { text -> VALUES.firstOrNull { it in text } }
        if (from?.value(id) == null || field == null) Unset
        else Text(json.getValue(field).string(), typed = true)
      }
      "name" -> listing?.names?.get(id(argument(0)))?.let { Text(it.name) } ?: Unset
      "uses" -> Number(symbol(id(argument(0)))?.uses?.toDouble() ?: 0.0)
      else -> fail("no function ${e.name}")
    }
  }

  /** What sub puts in a match's place: `&` is the match, and with [groups] `\1` a part of it. */
  private fun inserted(by: String, match: Match, groups: Boolean): String = buildString {
    var i = 0
    while (i < by.length) {
      if (!groups && by[i] == '\\') {
        // For sub, backslashes are pairs only right before an &.
        val run = by.drop(i).takeWhile { it == '\\' }.length
        i += run
        if (by.getOrNull(i) != '&') append("\\".repeat(run))
        else {
          append("\\".repeat(run / 2))
          if (run % 2 == 1) append(by[i++])
        }
        continue
      }
      val c = by[i++]
      val escaped = by.getOrNull(i)
      when {
        c == '&' -> append(match.value)
        c != '\\' || escaped == null -> append(c)
        escaped == '&' || escaped == '\\' -> append(escaped).also { i++ }
        escaped.isDigit() ->
          append((escaped.digitToInt().takeIf { it < match.groups }?.let(match::group) ?: ""))
            .also { i++ }
        else -> append(c)
      }
    }
  }

  private companion object {
    const val BUFFER = 1 shl 16
    const val MAX_CALLS = 2_000
    val BLANKS = Regex("[ \t\n]+")
    /** The fields that hold what a constant is. */
    val VALUES = listOf("text", "argb", "value")
  }
}

/** What describes the operation rather than being in it. */
private val OWN = setOf("size", "offset", "depth")

private val PERCENT = Regex("[-+ #0-9.]*%")

/** C's printf, for awk's values, with [text] to write one as text. */
internal fun format(
  format: String,
  values: List<AwkValue>,
  text: (AwkValue) -> String,
): String = buildString {
  var next = 0
  var i = 0
  while (i < format.length) {
    val c = format[i++]
    if (c != '%') {
      append(c)
      continue
    }
    // As C's, whatever its width: `%5%` is a percent sign too.
    val percent = PERCENT.matchAt(format, i)
    if (percent != null) {
      append('%')
      i = percent.range.last + 1
      continue
    }
    val match = CONVERSION.matchAt(format, i) ?: fail("bad format $format")
    i = match.range.last + 1
    val (given, widthText, precisionText, conversion) = match.destructured
    fun count(said: String): Int? =
      if (said == "*") values.getOrNull(next++)?.number?.roundToInt() ?: 0 else said.toIntOrNull()
    val wide = count(widthText) ?: 0
    val flags = if (wide < 0) "$given-" else given
    val width = wide.absoluteValue
    val precision = if (precisionText.isEmpty()) null else count(precisionText.drop(1)) ?: 0
    val value = values.getOrNull(next++) ?: Unset
    val body =
      when (conversion) {
        "d",
        "i" ->
          padded(
            decimals(truncate(value.number), 'f', 0).let { if (it == "-0") "0" else it },
            precision,
          )
        "u",
        "x",
        "X",
        "o" -> {
          val radix = if (conversion == "o") 8 else if (conversion == "u") 10 else 16
          val digits = value.number.toLong().toString(radix)
          val prefix = if ('#' in flags && radix != 10) (if (radix == 8) "0" else "0x") else ""
          (prefix + padded(digits, precision)).let { if (conversion == "X") it.uppercase() else it }
        }
        "c" ->
          if (value !is Text || value.numeric)
            value.number.toInt().let { code ->
              if (code < 0x10000) code.toChar().toString()
              else
                charArrayOf(
                    (0xd7c0 + (code shr 10)).toChar(),
                    (0xdc00 + (code and 0x3ff)).toChar(),
                  )
                  .concatToString()
            }
          else text(value).take(1)
        "s" -> text(value).let { if (precision == null) it else it.take(precision) }
        else -> real(value.number, conversion[0], precision ?: 6, '#' in flags)
      }
    val signs = conversion !in "sc" && conversion !in "xXou"
    val signed =
      when {
        !signs || body.startsWith("-") -> body
        '+' in flags -> "+$body"
        ' ' in flags -> " $body"
        else -> body
      }
    append(
      when {
        '-' in flags -> signed.padEnd(width)
        '0' in flags && conversion !in "sc" && (precision == null || conversion !in "dixXou") -> {
          val sign = signed.takeWhile { it in "+- " }
          sign + signed.drop(sign.length).padStart(width - sign.length, '0')
        }
        else -> signed.padStart(width)
      },
    )
  }
}

private val CONVERSION =
  Regex("""([-+ 0#']*)(\d+|\*)?(\.(?:\d+|\*)?)?[hlLqjzt]*([diouxXeEfFgGcs])""")

private fun padded(digits: String, count: Int?): String {
  val sign = if (digits.startsWith("-")) "-" else ""
  return sign + digits.drop(sign.length).padStart(count ?: 0, '0')
}

private fun real(value: Double, conversion: Char, precision: Int, keepZeros: Boolean): String {
  if (value.isNaN()) return "nan"
  if (value.isInfinite()) return if (value < 0) "-inf" else "inf"
  val text =
    when (conversion.lowercaseChar()) {
      'g' -> {
        val digits = precision.coerceAtLeast(1)
        val scientific = decimals(value, 'e', digits - 1)
        val exponent = scientific.substringAfter('e').toInt()
        val small = exponent < -4 || exponent >= digits
        val written = if (small) scientific else decimals(value, 'f', digits - 1 - exponent)
        if (keepZeros) written
        else {
          val mantissa = written.substringBefore('e')
          val short = if ('.' in mantissa) mantissa.trimEnd('0').trimEnd('.') else mantissa
          short + written.drop(mantissa.length)
        }
      }
      else -> decimals(value, conversion.lowercaseChar(), precision)
    }
  return if (conversion.isUpperCase()) text.uppercase() else text
}
