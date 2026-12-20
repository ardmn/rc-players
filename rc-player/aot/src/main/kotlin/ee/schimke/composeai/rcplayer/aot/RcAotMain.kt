package ee.schimke.composeai.rcplayer.aot

import java.io.File
import kotlin.system.exitProcess

/**
 * `RcAotMain --package=<p> --out=<dir> [--mode=bytes|document|direct] [--optimize=true|false]
 * [--visibility=public|internal] [--strict=true|false] <.rc>...`
 *
 * Writes one Kotlin file per document into `<dir>/<package path>/`, and deletes any other `.kt`
 * file there, so a document removed from the inputs leaves no stale player behind.
 *
 * `--visibility=internal` makes every generated top-level declaration `internal`, for a library
 * that wraps the players in its own API rather than publishing them. `--strict=true` makes direct
 * mode fail, naming each document it cannot compile and why, instead of skipping it and writing a
 * coverage report: what the Gradle plugin passes, since a published library that silently lost a
 * component would only find out from its users.
 */
public object RcAotMain {
  @JvmStatic
  public fun main(args: Array<String>) {
    val flags =
      args
        .filter { it.startsWith("--") }
        .associate {
          val (key, value) =
            it.removePrefix("--").split('=', limit = 2).let { p -> p[0] to p.getOrElse(1) { "" } }
          key to value
        }
    val inputs = args.filterNot { it.startsWith("--") }.map(::File)
    val visibility = flags["visibility"] ?: "public"
    require(visibility == "public" || visibility == "internal") {
      "--visibility must be public or internal, not $visibility"
    }
    if (flags["mode"] == "direct") {
      val refused =
        direct(
          inputs,
          flags["package"] ?: error("--package is required"),
          File(flags["out"] ?: error("--out is required")),
          visibility,
          strict = flags["strict"]?.toBooleanStrict() ?: false,
        )
      if (refused.isNotEmpty()) {
        System.err.println(refusalMessage(refused))
        exitProcess(STRICT_REFUSAL_EXIT)
      }
      return
    }
    val options =
      RcAotOptions(
        packageName = flags["package"] ?: error("--package is required"),
        mode = RcAotMode.valueOf((flags["mode"] ?: "bytes").uppercase()),
        optimize = flags["optimize"]?.toBooleanStrict() ?: true,
      )
    val out =
      File(flags["out"] ?: error("--out is required"), options.packageName.replace('.', '/'))
    out.mkdirs()
    val written = HashSet<String>()
    val outputs = LinkedHashMap<String, RcAotOutput>()
    for (input in inputs.sortedBy { it.name }) {
      val output = RcAotCompiler.compile(input.name, input.readBytes(), options)
      check(written.add(output.fileName)) { collision(input, output) }
      File(out, output.fileName).writeText(withVisibility(output.source, visibility))
      outputs[input.name] = output
    }
    File(out, INDEX_FILE)
      .writeText(withVisibility(RcAotCompiler.index(outputs, options.packageName), visibility))
    written += INDEX_FILE
    out.listFiles { f -> f.extension == "kt" && f.name !in written }?.forEach { it.delete() }
  }

  /**
   * The message a strict direct compile fails with: every refused document and what stopped it, and
   * what to do about it.
   */
  internal fun refusalMessage(refused: Map<String, String>): String = buildString {
    appendLine(
      "rc-player-aot: ${refused.size} document(s) cannot be compiled straight to Compose:",
    )
    refused.forEach { (name, reason) -> appendLine("  $name: $reason") }
    append(
      "Play them with the shared player instead: move them to a document set with " +
        "mode = \"player\".",
    )
  }

  /**
   * Two documents that would generate the same file: the second would replace the first in the
   * output and the index, and the build would publish one component fewer than it was given.
   */
  private fun collision(input: File, output: RcAotOutput): String =
    "rc-player-aot: ${input.path} generates ${output.fileName}, as an earlier document does. " +
      "Rename one: the file name is the player's name."

  /**
   * Makes every top-level declaration [visibility]. The compilers write `public` at the start of
   * each top-level line and nowhere else at column 0, so this is a rewrite of those lines; members
   * of an `internal` object keep `public`, which the compiler reads as `internal` anyway.
   */
  internal fun withVisibility(source: String, visibility: String): String =
    if (visibility == "public") source else source.replace(TOP_LEVEL_PUBLIC, "$visibility ")

  /**
   * The direct-Compose compile: every document it can compile, `RcAotDirectSupport.kt` and an index
   * of the players. Returns the documents it refused, by name, when [strict]; otherwise writes
   * `rc-aot-direct-coverage.txt` naming what stopped each of them and returns nothing.
   */
  private fun direct(
    inputs: List<File>,
    packageName: String,
    root: File,
    visibility: String,
    strict: Boolean,
  ): Map<String, String> {
    val out = File(root, packageName.replace('.', '/'))
    out.mkdirs()
    out.listFiles { f -> f.extension == "kt" }?.forEach { it.delete() }
    val compiled = LinkedHashMap<String, RcAotOutput>()
    val refused = LinkedHashMap<String, String>()
    for (input in inputs.sortedBy { it.name }) {
      try {
        val output = RcAotDirectCompiler.compile(input.name, input.readBytes(), packageName)
        check(compiled.values.none { it.fileName == output.fileName } && input.name !in compiled) {
          collision(input, output)
        }
        File(out, output.fileName).writeText(withVisibility(output.source, visibility))
        compiled[input.name] = output
      } catch (e: RcAotUnsupportedValue) {
        refused[input.name] = e.message.orEmpty()
      }
    }
    File(out, "RcAotDirectSupport.kt")
      .writeText(withVisibility(RcAotDirectCompiler.support(packageName), visibility))
    if (strict && refused.isNotEmpty()) return refused
    File(out, INDEX_FILE)
      .writeText(
        withVisibility(
          buildString {
            appendLine("// Generated by :rc-player-aot (direct Compose). Do not edit.")
            appendLine()
            appendLine("package $packageName")
            appendLine()
            appendLine("import androidx.compose.runtime.Composable")
            appendLine("import androidx.compose.ui.Modifier")
            appendLine()
            appendLine("/** The documents compiled straight to Compose, by file name. */")
            appendLine("public object RcAotDocuments {")
            appendLine("  public val players: Map<String, @Composable (Modifier) -> Unit> =")
            appendLine("    mapOf(")
            for ((name, output) in compiled) {
              appendLine(
                "      ${RcAotLiteralEmitter.stringLiteral(name)} to { modifier -> ${output.functionName}(modifier) },",
              )
            }
            appendLine("    )")
            appendLine()
            appendLine("  /** Each document's declared width and height, in pixels. */")
            appendLine("  public val sizes: Map<String, Pair<Int, Int>> =")
            appendLine("    mapOf(")
            for ((name, output) in compiled) {
              appendLine(
                "      ${RcAotLiteralEmitter.stringLiteral(name)} to (${output.width} to ${output.height}),",
              )
            }
            appendLine("    )")
            appendLine("}")
          },
          visibility,
        ),
      )
    if (strict) return emptyMap()
    val reasons =
      refused.values.map {
        it.substringBefore(" ") + " " + it.substringAfter(" ").replace(Regex("-?[0-9]+"), "#")
      }
    File(root, "rc-aot-direct-coverage.txt")
      .writeText(
        buildString {
          appendLine("compiled ${compiled.size} of ${inputs.size}")
          appendLine()
          appendLine("Refusals by reason:")
          reasons
            .groupingBy { it }
            .eachCount()
            .entries
            .sortedByDescending { it.value }
            .forEach { (reason, count) -> appendLine("  $count  $reason") }
          appendLine()
          compiled.keys.forEach { appendLine("ok      $it") }
          refused.forEach { (name, reason) -> appendLine("refused $name: $reason") }
        },
      )
    return emptyMap()
  }

  private const val INDEX_FILE = "RcAotDocuments.kt"

  /** The exit status of a strict direct compile that refused a document. */
  internal const val STRICT_REFUSAL_EXIT: Int = 2

  private val TOP_LEVEL_PUBLIC = Regex("(?m)^public ")
}
