package ee.schimke.composeai.rctools

/**
 * One tool: its name, what it does in a line, its usage, and the work, which returns the status.
 */
internal class Tool(
  val name: String,
  val like: String,
  val summary: String,
  val usage: String,
  val run: Io.(args: List<String>) -> Int,
)

/** Every tool, in the order `rctools` lists them. */
internal val TOOLS: List<Tool> =
  listOf(
    RCCAT,
    RCINFO,
    RCLINT,
    RCSED,
    RCAWK,
    RCEDIT,
    RCDIFF,
    RCPATCH,
    RC2KT,
    RCSOCAT,
    RCTAR,
  )

/**
 * Runs the tool this program was called as ([program], a link's name), or the one its first
 * argument names: `rccat a.rc` and `rctools rccat a.rc` are the same.
 */
internal fun run(
  program: String,
  args: List<String>,
  io: Io,
  tools: List<Tool> = TOOLS,
): Int {
  val called = program.substringAfterLast('/').removeSuffix(".kexe")
  val linked = tools.firstOrNull { it.name == called }
  val tool = linked ?: tools.firstOrNull { it.name == args.firstOrNull() }
  if (tool == null) {
    val asked = args.firstOrNull()
    // For `install.sh`, which makes a link for each.
    if (asked == "--names") {
      tools.forEach { io.println(it.name) }
      return 0
    }
    if (asked != null && asked != "--help" && asked != "-h") {
      io.error("rctools: no tool is called $asked\n")
      return 2
    }
    io.println("Tools for Remote Compose documents and streams. Each is a link to this program,")
    io.println("or `rctools TOOL …`. TOOL --help says how it is used.\n")
    for (each in tools) {
      io.println("  ${each.name.padEnd(8)} ${("(" + each.like + ")").padEnd(14)} ${each.summary}")
    }
    return 0
  }
  val own = if (linked != null) args else args.drop(1)
  if (own.firstOrNull() == "--help") {
    io.println("${tool.name}: ${tool.summary}\n\n${tool.usage.trimIndent()}")
    return 0
  }
  return try {
    tool.run(io, own)
  } catch (e: ToolFailure) {
    io.error("${tool.name}: ${e.message}\n")
    e.status
  }
}
