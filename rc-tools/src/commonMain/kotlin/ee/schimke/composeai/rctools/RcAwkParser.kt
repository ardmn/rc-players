package ee.schimke.composeai.rctools

/** What an awk program is made of. Names are found when it runs, but for a function's own. */
internal sealed interface Expr {
  class Constant(val value: AwkValue) : Expr

  class Pattern(val source: String) : Expr {
    val ready = posixPattern(source, Syntax.AWK)
  }

  /** What can be set. */
  sealed interface Target : Expr

  /** A variable, or a field of the operation, which goes before one of the same name. */
  class Variable(val name: String) : Target

  /** A function's parameter. */
  class Local(val at: Int, val name: String) : Target

  /** `$1`, or `$0`, the line. */
  class Column(val number: Expr) : Target

  class Element(val array: Expr, val keys: List<Expr>) : Target

  /** `(a, b)`, which is only for `in` and `print`. */
  class Group(val values: List<Expr>) : Expr

  class In(val keys: List<Expr>, val array: Expr) : Expr

  class Assign(val target: Target, val operator: String, val value: Expr) : Expr

  class Step(val target: Target, val by: Int, val before: Boolean) : Expr

  class Unary(val operator: String, val value: Expr) : Expr

  class Binary(val operator: String, val left: Expr, val right: Expr) : Expr

  class Match(val value: Expr, val pattern: Expr, val inverted: Boolean) : Expr

  class Choice(val test: Expr, val yes: Expr, val no: Expr) : Expr

  class Builtin(val name: String, val arguments: List<Expr>) : Expr

  class Call(val name: String, val arguments: List<Expr>, val at: Int) : Expr

  /** From the document, from the file [from], or with [command] from what a command prints. */
  class Getline(val into: Target?, val from: Expr?, val command: Boolean) : Expr
}

internal sealed interface Statement {
  class Do(val expression: Expr) : Statement

  /** [to] is a file with `>` and `>>`, and a command with `|`. */
  class Print(val values: List<Expr>, val format: Boolean, val how: String?, val to: Expr?) :
    Statement

  class If(val test: Expr, val yes: Statement, val no: Statement?) : Statement

  class While(val test: Expr, val body: Statement) : Statement

  class DoWhile(val body: Statement, val test: Expr) : Statement

  class For(val first: Statement?, val test: Expr?, val next: Statement?, val body: Statement) :
    Statement

  class ForIn(val into: Expr.Target, val array: Expr, val body: Statement) : Statement

  /** Runs from the first case that matches [value], or the default, on to a break. */
  class Switch(val value: Expr, val cases: List<Case>) : Statement

  /** [match] is a constant or a pattern, and null for the default. */
  class Case(val match: Expr?, val body: Block)

  class Delete(val array: Expr, val keys: List<Expr>?) : Statement

  class Block(val statements: List<Statement>) : Statement

  data object Next : Statement

  data object NextFile : Statement

  data object Drop : Statement

  data object Break : Statement

  data object Continue : Statement

  class Exit(val status: Expr?) : Statement

  class Return(val value: Expr?) : Statement
}

internal class Rule(val from: Expr?, val to: Expr?, val action: Statement?) {
  var active = false
}

internal class Function(val name: String, val parameters: List<String>) {
  var body: Statement = Statement.Block(emptyList())
}

internal class AwkProgram(
  val begin: List<Statement>,
  val rules: List<Rule>,
  val end: List<Statement>,
  val functions: Map<String, Function>,
)

/** Reads an awk program: patterns, actions and functions, with awk's precedence. */
internal class AwkParser(private val source: String) {
  private enum class Kind {
    NUMBER,
    TEXT,
    NAME,
    /** A name with a parenthesis right after it. */
    CALL,
    PATTERN,
    SIGN,
    NEWLINE,
    END,
  }

  private class Token(val kind: Kind, val text: String, val at: Int, val value: Double = 0.0)

  private val tokens = scan()
  private var at = 0
  /** Whether a `>` here would be print's redirection rather than a comparison. */
  private var noGreater = false
  private var parameters = emptyList<String>()
  private val functions = LinkedHashMap<String, Function>()
  private val calls = ArrayList<Expr.Call>()

  private val token: Token
    get() = tokens[at]

  private fun scan(): List<Token> {
    val found = ArrayList<Token>()
    var i = 0
    while (i < source.length) {
      val c = source[i]
      val start = i
      when {
        c == '\n' -> found += Token(Kind.NEWLINE, "a new line", i++)
        c.isWhitespace() -> i++
        c == '\\' && source.getOrNull(i + 1) == '\n' -> i += 2
        c == '\\' && source.startsWith("\r\n", i + 1) -> i += 3
        c == '#' -> while (i < source.length && source[i] != '\n') i++
        c.isDigit() || (c == '.' && source.getOrNull(i + 1)?.isDigit() == true) -> {
          val hex = HEX.matchAt(source, i)?.value
          val text = hex ?: NUMBER.matchAt(source, i)!!.value
          i += text.length
          val value = hex?.drop(2)?.toLong(16)?.toDouble() ?: text.toDouble()
          found += Token(Kind.NUMBER, text, start, value)
        }
        c.isLetter() || c == '_' -> {
          while (i < source.length && (source[i].isLetterOrDigit() || source[i] == '_')) i++
          val name = source.substring(start, i)
          val call = source.getOrNull(i) == '(' && name !in KEYWORDS
          found += Token(if (call) Kind.CALL else Kind.NAME, name, start)
        }
        c == '"' -> {
          val end = closing('"', i + 1, "a string")
          found += Token(Kind.TEXT, unescaped(source.substring(i + 1, end)), start)
          i = end + 1
        }
        c == '/' && startsPattern(found.lastOrNull()) -> {
          val end = closing('/', i + 1, "a pattern")
          found += Token(Kind.PATTERN, source.substring(i + 1, end).replace("\\/", "/"), start)
          i = end + 1
        }
        else -> {
          val sign =
            SIGNS.firstOrNull { source.startsWith(it, i) } ?: fail("program: unexpected $c")
          i += sign.length
          // Some write a power so.
          found += Token(Kind.SIGN, sign.replace("**", "^"), start)
        }
      }
    }
    found += Token(Kind.END, "the end", source.length)
    return found
  }

  private fun closing(quote: Char, from: Int, what: String): Int {
    var i = from
    var bracket = false
    while (true) {
      when (source.getOrNull(i)) {
        null -> fail("program: $what is not closed")
        '\n' -> if (quote == '/') fail("program: $what is not closed")
        '\\' -> i++
        '[' ->
          if (quote == '/' && !bracket) {
            bracket = true
            // A bracket's first ] is itself.
            if (source.getOrNull(i + 1) == '^') i++
            if (source.getOrNull(i + 1) == ']') i++
          }
        ']' -> bracket = false
        quote -> if (!bracket) return i
      }
      i++
    }
  }

  /** Whether a `/` here opens a pattern rather than dividing what came before it. */
  private fun startsPattern(before: Token?): Boolean =
    when (before?.kind) {
      Kind.NUMBER,
      Kind.TEXT,
      Kind.PATTERN -> false
      Kind.NAME -> before.text in KEYWORDS
      Kind.SIGN -> before.text !in setOf(")", "]", "$", "++", "--")
      else -> true
    }

  fun program(): AwkProgram {
    val begin = ArrayList<Statement>()
    val rules = ArrayList<Rule>()
    val end = ArrayList<Statement>()
    separators()
    while (token.kind != Kind.END) {
      when {
        takeName("BEGIN") -> begin += block()
        takeName("END") -> end += block()
        takeName("function") || takeName("func") -> function()
        sees("{") -> rules += Rule(null, null, block())
        else -> {
          val from = expression()
          val to =
            if (take(",")) {
              newlines()
              expression()
            } else null
          rules += Rule(from, to, if (sees("{")) block() else null)
        }
      }
      if (token.kind !in setOf(Kind.NEWLINE, Kind.END) && !sees(";") && tokens[at - 1].text != "}")
        unexpected("a new rule")
      separators()
    }
    for (call in calls) {
      val function =
        functions[call.name]
          ?: fail("program, at character ${call.at + 1}: no function ${call.name}")
      if (call.arguments.size > function.parameters.size)
        fail("${call.name} takes ${plural(function.parameters.size, "argument")}")
    }
    return AwkProgram(begin, rules, end, functions)
  }

  private fun function() {
    val name = token.text
    if (token.kind != Kind.CALL && token.kind != Kind.NAME) unexpected("a function's name")
    if (name in BUILTINS || name in KEYWORDS) unexpected("a name that is not awk's own")
    if (name in functions) fail("program: two functions are called $name")
    at++
    expect("(")
    val names = ArrayList<String>()
    if (!sees(")")) {
      do {
        newlines()
        names += name()
      } while (take(","))
    }
    expect(")")
    newlines()
    val function = Function(name, names)
    functions[name] = function
    parameters = names
    function.body = block()
    parameters = emptyList()
  }

  private fun separators() {
    while (token.kind == Kind.NEWLINE || sees(";")) at++
  }

  private fun newlines() {
    while (token.kind == Kind.NEWLINE) at++
  }

  private fun block(): Statement.Block {
    expect("{")
    separators()
    val statements = statements { sees("}") }
    at++
    return Statement.Block(statements)
  }

  private inline fun statements(ended: () -> Boolean): List<Statement> {
    val statements = ArrayList<Statement>()
    while (!ended()) {
      statements += statement()
      if (!sees("}") && token.kind != Kind.NEWLINE && !sees(";") && !endedBlock())
        unexpected("; or }")
      separators()
    }
    return statements
  }

  private fun endedBlock(): Boolean =
    tokens[at - 1].let { it.kind == Kind.SIGN && (it.text == "}" || it.text == ";") }

  private fun statement(): Statement {
    if (sees("{")) return block()
    return when {
      takeName("if") -> {
        val test = parenthesized()
        val yes = body()
        val mark = at
        separators()
        val no = if (takeName("else")) body() else null.also { at = mark }
        Statement.If(test, yes, no)
      }
      takeName("while") -> Statement.While(parenthesized(), body())
      takeName("do") -> {
        val body = body()
        separators()
        if (!takeName("while")) unexpected("while")
        Statement.DoWhile(body, parenthesized())
      }
      takeName("for") -> loop()
      takeName("switch") -> switch()
      else -> simple()
    }
  }

  private fun switch(): Statement {
    val value = parenthesized()
    newlines()
    expect("{")
    separators()
    val cases = ArrayList<Statement.Case>()
    while (!take("}")) {
      val match =
        when {
          takeName("case") -> unary()
          takeName("default") -> null
          else -> unexpected("case, default or }")
        }
      if (match == null && cases.any { it.match == null })
        fail("program: a switch has two defaults")
      expect(":")
      separators()
      cases += Statement.Case(match, Statement.Block(statements(::endsCase)))
    }
    return Statement.Switch(value, cases)
  }

  private fun endsCase(): Boolean =
    sees("}") ||
      (token.kind == Kind.NAME &&
        (token.text == "case" || (token.text == "default" && tokens[at + 1].text == ":")))

  private fun parenthesized(): Expr {
    expect("(")
    val value = expression()
    expect(")")
    return value
  }

  private fun body(): Statement {
    newlines()
    if (take(";")) return Statement.Block(emptyList())
    return statement()
  }

  private fun loop(): Statement {
    expect("(")
    if (token.kind == Kind.NAME && tokens[at + 1].text == "in" && tokens[at + 3].text == ")") {
      val into = variable(name())
      at++
      val array = variable(name())
      expect(")")
      return Statement.ForIn(into, array, body())
    }
    val first = if (sees(";")) null else simple()
    expect(";")
    newlines()
    val test = if (sees(";")) null else expression()
    expect(";")
    newlines()
    val next = if (sees(")")) null else simple()
    expect(")")
    return Statement.For(first, test, next, body())
  }

  private fun simple(): Statement =
    when {
      takeName("next") -> Statement.Next
      takeName("nextfile") -> Statement.NextFile
      takeName("drop") -> Statement.Drop
      takeName("break") -> Statement.Break
      takeName("continue") -> Statement.Continue
      takeName("exit") -> Statement.Exit(if (endsStatement()) null else expression())
      takeName("return") -> Statement.Return(if (endsStatement()) null else expression())
      takeName("delete") -> {
        val array = variable(name())
        Statement.Delete(array, if (take("[")) list("]") else null)
      }
      takeName("print") -> print(format = false)
      takeName("printf") -> print(format = true)
      else -> Statement.Do(expression())
    }

  private fun endsStatement() =
    token.kind == Kind.NEWLINE || token.kind == Kind.END || sees(";") || sees("}")

  private fun print(format: Boolean): Statement {
    val values = ArrayList<Expr>()
    noGreater = true
    if (!endsStatement() && !sees(">") && !sees(">>") && !sees("|")) {
      do {
        newlines()
        values += expression()
      } while (take(","))
    }
    // `print (a, b)` is a list in parentheses.
    val printed = (values.singleOrNull() as? Expr.Group)?.values ?: values
    if (format && printed.isEmpty()) unexpected("a format")
    val how = listOf(">>", ">", "|").firstOrNull(::take)
    val to = if (how == null) null else joined()
    noGreater = false
    return Statement.Print(printed, format, how, to)
  }

  private inline fun <T> inside(parse: () -> T): T {
    val outside = noGreater
    noGreater = false
    return parse().also { noGreater = outside }
  }

  private fun list(close: String): List<Expr> = inside {
    val values = ArrayList<Expr>()
    newlines()
    if (!sees(close)) {
      do {
        newlines()
        values += expression()
      } while (take(","))
    }
    newlines()
    expect(close)
    values
  }

  private fun expression(): Expr {
    val test = or()
    if (!take("?")) return test
    newlines()
    val yes = expression()
    newlines()
    expect(":")
    newlines()
    return Expr.Choice(test, yes, expression())
  }

  private fun or(): Expr = left({ and() }, "||")

  private fun and(): Expr = left({ membership() }, "&&")

  private fun membership(): Expr {
    var value = matching()
    while (takeName("in")) {
      val keys = (value as? Expr.Group)?.values ?: listOf(value)
      value = Expr.In(keys, variable(name()))
    }
    return value
  }

  private fun matching(): Expr {
    var value = comparison()
    while (sees("~") || sees("!~")) {
      val inverted = token.text == "!~"
      at++
      value = Expr.Match(value, comparison(), inverted)
    }
    return value
  }

  private fun comparison(): Expr {
    var value = joined()
    while (sees("|") && tokens[at + 1].text == "getline") {
      at += 2
      value = Expr.Getline(target(), value, command = true)
    }
    if (token.kind != Kind.SIGN || token.text !in COMPARISONS) return value
    if (token.text == ">" && noGreater) return value
    val operator = token.text.also { at++ }
    return Expr.Binary(operator, value, joined())
  }

  /** Two values side by side are joined, unless the second is an operator to come. */
  private fun joined(): Expr {
    var value = sum()
    while (startsValue()) value = Expr.Binary(" ", value, sum())
    return value
  }

  private fun startsValue(): Boolean =
    when (token.kind) {
      Kind.NUMBER,
      Kind.TEXT,
      Kind.CALL -> true
      Kind.NAME -> token.text !in KEYWORDS
      Kind.SIGN -> token.text in setOf("(", "$", "++", "--", "!")
      else -> false
    }

  private fun sum(): Expr = left({ product() }, "+", "-")

  private fun product(): Expr = left({ unary() }, "*", "/", "%")

  private fun unary(): Expr {
    for (operator in listOf("!", "-", "+")) {
      if (!take(operator)) continue
      return Expr.Unary(operator, unary())
    }
    val base = stepped()
    return if (take("^")) Expr.Binary("^", base, unary()) else base
  }

  private fun stepped(): Expr {
    for ((sign, by) in STEPS) {
      if (take(sign)) return Expr.Step(target() ?: unexpected("a variable"), by, before = true)
    }
    val value = primary()
    if (value !is Expr.Target) return value
    for ((sign, by) in STEPS) if (take(sign)) return Expr.Step(value, by, before = false)
    if (token.kind != Kind.SIGN || token.text !in ASSIGNMENTS) return value
    val operator = token.text
    at++
    newlines()
    return Expr.Assign(value, operator, expression())
  }

  /** What can be set, if that is next. */
  private fun target(): Expr.Target? {
    if (take("$")) return column()
    if (token.kind != Kind.NAME || token.text in KEYWORDS || token.text in SPACED) return null
    val variable = variable(name())
    return if (take("[")) Expr.Element(variable, list("]")) else variable
  }

  /** `$NF-1` is one less than the last column, and `$i++` adds to the column. */
  private fun column(): Expr.Target {
    for ((sign, by) in STEPS) {
      if (take(sign))
        return Expr.Column(Expr.Step(target() ?: unexpected("a variable"), by, before = true))
    }
    if (take("-")) return Expr.Column(Expr.Unary("-", primary()))
    return Expr.Column(primary())
  }

  private fun variable(name: String): Expr.Target {
    val local = parameters.indexOf(name)
    return if (local >= 0) Expr.Local(local, name) else Expr.Variable(name)
  }

  private fun primary(): Expr {
    val start = token
    at++
    when (start.kind) {
      Kind.NUMBER -> return Expr.Constant(Number(start.value))
      Kind.TEXT -> return Expr.Constant(Text(start.text))
      Kind.PATTERN -> return Expr.Pattern(start.text)
      Kind.CALL,
      Kind.NAME -> {
        if (start.text == "getline") {
          val into = target()
          return Expr.Getline(into, if (take("<")) primary() else null, command = false)
        }
        if (start.kind == Kind.CALL || (start.text in SPACED && sees("("))) {
          expect("(")
          val arguments = list(")")
          if (start.text in BUILTINS) return Expr.Builtin(start.text, arguments)
          return Expr.Call(start.text, arguments, start.at).also(calls::add)
        }
        // `length` alone is the length of the line.
        if (start.text == "length") return Expr.Builtin("length", emptyList())
        if (start.text !in KEYWORDS) {
          at--
          return target() ?: unexpected("( after ${start.text}")
        }
      }
      Kind.SIGN ->
        when (start.text) {
          "$" -> return column()
          "(" -> {
            val values = list(")")
            if (values.size != 1) return Expr.Group(values)
            // In parentheses a target is only a value: `(x) = 1` is not an assignment.
            return values.single().let { if (it is Expr.Target) Expr.Unary("()", it) else it }
          }
          "-",
          "+",
          "!" -> return Expr.Unary(start.text, unary())
        }
      else -> {}
    }
    at--
    unexpected("a value")
  }

  private inline fun left(next: () -> Expr, vararg operators: String): Expr {
    var value = next()
    while (token.kind == Kind.SIGN && token.text in operators) {
      val operator = token.text
      at++
      if (operator == "&&" || operator == "||") newlines()
      value = Expr.Binary(operator, value, next())
    }
    return value
  }

  private fun sees(sign: String): Boolean = token.kind == Kind.SIGN && token.text == sign

  private fun take(sign: String): Boolean = sees(sign).also { if (it) at++ }

  private fun takeName(name: String): Boolean =
    (token.kind == Kind.NAME && token.text == name).also { if (it) at++ }

  private fun name(): String {
    if (token.kind != Kind.NAME || token.text in KEYWORDS || token.text in SPACED)
      unexpected("a name")
    return token.text.also { at++ }
  }

  private fun expect(sign: String) {
    if (!take(sign)) unexpected(sign)
  }

  private fun unexpected(expected: String): Nothing =
    fail("program, at character ${token.at + 1}: expected $expected, not ${token.text}")

  private companion object {
    val NUMBER = Regex("""(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?""")
    val HEX = Regex("""0[xX][0-9a-fA-F]+""")
    val KEYWORDS =
      setOf(
        "BEGIN",
        "END",
        "function",
        "func",
        "if",
        "else",
        "while",
        "do",
        "for",
        "in",
        "next",
        "nextfile",
        "drop",
        "break",
        "continue",
        "exit",
        "return",
        "delete",
        "switch",
        "case",
        "getline",
        "print",
        "printf",
      )
    /** Awk's own, which may have a space before their parenthesis. */
    val SPACED =
      ("length substr index split sub gsub gensub match sprintf sin cos atan2 exp log sqrt int rand " +
          "srand tolower toupper system close fflush systime and or xor lshift rshift compl " +
          "strtonum asort asorti")
        .split(' ')
        .toSet()
    /** What rcawk adds, which are also what fields are called. */
    val BUILTINS = SPACED + setOf("name", "value", "uses")
    val ASSIGNMENTS = setOf("=", "+=", "-=", "*=", "/=", "%=", "^=")
    val COMPARISONS = setOf("==", "!=", "<=", ">=", "<", ">")
    val STEPS = listOf("++" to 1, "--" to -1)
    /** Longest first. */
    val SIGNS =
      ("**= && || == != <= >= !~ ++ -- += -= *= /= %= ^= ** >> { } ( ) [ ] ; , + - * / % ^ ! < > = " +
          "~ ? : | $")
        .split(' ')
  }
}

/**
 * [text] with its escapes read. What is no escape keeps its backslash, for a pattern it becomes.
 */
internal fun unescaped(text: String): String = buildString {
  var i = 0
  while (i < text.length) {
    val c = text[i++]
    if (c != '\\' || i == text.length) {
      append(c)
      continue
    }
    when (val escaped = text[i++]) {
      'n' -> append('\n')
      't' -> append('\t')
      'r' -> append('\r')
      'a' -> append('\u0007')
      'b' -> append('\b')
      'f' -> append('\u000c')
      'v' -> append('\u000b')
      '"',
      '\\',
      '/' -> append(escaped)
      '\n' -> {}
      in '0'..'7' -> {
        var end = i
        while (end < text.length && end < i + 2 && text[end] in '0'..'7') end++
        append(text.substring(i - 1, end).toInt(8).toChar())
        i = end
      }
      'x' -> {
        var end = i
        while (end < text.length && end < i + 2 && text[end].digitToIntOrNull(16) != null) end++
        if (end == i) append("\\x") else append(text.substring(i, end).toInt(16).toChar())
        i = end
      }
      else -> append('\\').append(escaped)
    }
  }
}
