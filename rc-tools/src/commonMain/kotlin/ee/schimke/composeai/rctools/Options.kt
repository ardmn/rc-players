package ee.schimke.composeai.rctools

/** A command line read the POSIX way: `-ab`, `-n3`, `-n 3`, and `--` before names like options. */
internal class Options(
  private val values: Map<Char, List<String>>,
  /** Each option with its value, as they were given. */
  val given: List<Pair<Char, String>>,
  val operands: List<String>,
) {
  operator fun contains(option: Char): Boolean = option in values

  operator fun get(option: Char): String? = values[option]?.last()

  fun all(option: Char): List<String> = values[option].orEmpty()

  fun number(option: Char, default: Double): Double {
    val text = this[option] ?: return default
    return text.toDoubleOrNull()?.takeIf { it.isFinite() }
      ?: fail("-$option takes a number, not $text")
  }

  fun whole(option: Char, default: Int): Int {
    val text = this[option] ?: return default
    return text.toIntOrNull() ?: fail("-$option takes a whole number, not $text")
  }

  companion object {
    /**
     * Reads [args] by [spec]: its letters are the options, and one followed by `:` takes a value,
     * or by `?` one only when it is written against it, as in `-i.bak`. With [inOrder], options end
     * at the first operand, as for a tool that runs another command.
     */
    fun parse(spec: String, args: List<String>, inOrder: Boolean = false): Options {
      val given = ArrayList<Pair<Char, String>>()
      val operands = ArrayList<String>()
      var i = 0
      while (i < args.size) {
        val arg = args[i++]
        if (arg == "--") {
          operands += args.drop(i)
          break
        }
        // `-,speed=4` is standard input with an option of its own, as an address may have.
        if (!arg.startsWith("-") || arg == "-" || arg.startsWith("-,")) {
          operands += arg
          if (!inOrder) continue
          operands += args.drop(i)
          break
        }
        if (arg.startsWith("--")) fail("unknown option $arg")
        var at = 1
        while (at < arg.length) {
          val option = arg[at++]
          val known = spec.indexOf(option)
          if (option == ':' || option == '?' || known < 0) fail("unknown option -$option")
          if (spec.getOrNull(known + 1) == '?') {
            given += option to arg.substring(at)
            break
          }
          if (spec.getOrNull(known + 1) != ':') {
            given += option to ""
            continue
          }
          val value =
            if (at < arg.length) arg.substring(at)
            else args.getOrNull(i++) ?: fail("-$option takes a value")
          given += option to value
          break
        }
      }
      return Options(given.groupBy({ it.first }, { it.second }), given, operands)
    }
  }
}
