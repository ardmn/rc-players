package ee.schimke.composeai.rcplayer.aot.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPreparedDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * `rcAotBenchmark`: what compiling a document ahead of time buys, three ways.
 * - **Warm** — in this process, after JIT warm-up: getting the `RcDocument`, preparing it, the
 *   first frame of a new player, and a steady frame. What an app pays once its code is compiled,
 *   which on Android is what a baseline profile arranges at install.
 * - **Cold** — a fresh JVM per run, every document played once: with the JIT, and with `-Xint`, the
 *   interpreter alone, the nearest a JVM comes to an Android app running code no profile covered.
 * - **Size** — the classes each variant adds, as class files, as a compressed jar and as DEX.
 *
 * Arguments: output directory, generated-source root, corpus directory, then document file names.
 */
object RcAotBenchmarkMain {
  @JvmStatic
  fun main(args: Array<String>) {
    val out = File(args[0]).also { it.mkdirs() }
    val generatedRoot = File(args[1])
    val corpus = File(args[2])
    val names = args.drop(3)
    val report = buildString {
      appendLine("# Ahead-of-time `.rc` documents: measurements")
      appendLine()
      appendLine(
        "${names.size} catalog-corpus documents; JVM ${System.getProperty("java.vm.name")} " +
          "${System.getProperty("java.version")}, ${Runtime.getRuntime().availableProcessors()} " +
          "CPUs, Compose Desktop `ImageComposeScene` (skiko software raster).",
      )
      appendLine()
      // -Prc.aot.sections=direct (or any of warm,cold,size,direct) measures only those.
      val sections =
        System.getProperty("rc.aot.sections")?.split(',')?.toSet()
          ?: setOf("warm", "cold", "size", "direct")
      if ("warm" in sections) appendWarm(corpus, names)
      if ("cold" in sections)
        appendCold(corpus, names, listOf("file") + RcAotVariants.compiled.map { it.name })
      if ("size" in sections) appendSize(corpus, names, generatedRoot)
      if ("direct" in sections) appendDirect(corpus, names.filter { it in RcAotDirect.players })
    }
    File(out, "aot-benchmark.md").writeText(report)
    println(report)
  }

  // --- warm ----------------------------------------------------------------------------------

  private fun StringBuilder.appendWarm(corpus: File, names: List<String>) {
    appendLine("## Warm (median µs, after warm-up)")
    appendLine()
    appendLine(
      "`file` reads the `.rc` file and decodes it; `bytes` decodes a compiled-in constant; " +
        "`document` runs the compiled constructor calls; `*opt` / `optimized` are the same after " +
        "`optimize()` at build time. First frame is a new scene, composition, layout and draw " +
        "with the document already prepared; steady frame is a later frame of the same player.",
    )
    appendLine()
    appendLine(
      "| Document | Ops | Ops opt | file | bytes | bytesopt | document | optimized | " +
        "prepare | prepare opt | first frame | first frame opt | frame | frame opt |",
    )
    appendLine(
      "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    )
    val totals = DoubleArray(12)
    for (name in names) {
      val file = File(corpus, name)
      val raw = RcDocumentCodec.decode(file.readBytes())
      val optimized = RcAotVariants.named("optimized").build.getValue(name)()
      val cells =
        listOf(
          time { RcDocumentCodec.decode(file.readBytes()) },
          time(block = RcAotVariants.named("bytes").build.getValue(name)),
          time(block = RcAotVariants.named("bytesopt").build.getValue(name)),
          time(block = RcAotVariants.named("document").build.getValue(name)),
          time(block = RcAotVariants.named("optimized").build.getValue(name)),
          time { RcPreparedDocument(raw) },
          time { RcPreparedDocument(optimized) },
        ) + frames(raw).toList() + frames(optimized).toList()
      // Reorder: first frame raw, first frame opt, frame raw, frame opt.
      val ordered = cells.take(7) + listOf(cells[7], cells[9], cells[8], cells[10])
      ordered.forEachIndexed { i, v -> totals[i] += v }
      appendLine(
        "| `${name.removeSuffix(".rc").take(44)}` | ${raw.operations.size} | " +
          "${optimized.operations.size} | " +
          ordered.joinToString(" | ") { us(it) } +
          " |",
      )
    }
    appendLine(
      "| **total** | | | " + totals.take(11).joinToString(" | ") { "**${us(it)}**" } + " |",
    )
    appendLine()
  }

  /** Median first frame and median steady frame of a player of [document], in µs. */
  private fun frames(document: RcDocument): Pair<Double, Double> {
    val prepared = RcPreparedDocument(document)
    return frames(document.header.width, document.header.height) {
      RcComposePlayer(prepared, Modifier.fillMaxSize())
    }
  }

  /** Median first frame and median steady frame of [content] at the document's size, in µs. */
  private fun frames(
    documentWidth: Int,
    documentHeight: Int,
    content: @Composable () -> Unit,
  ): Pair<Double, Double> {
    val width = documentWidth.coerceIn(1, 1024)
    val height = documentHeight.coerceIn(1, 1024)
    val first =
      time(warmup = 30, runs = 60) {
        val scene = scene(width, height, content)
        scene.render(0)
        scene.close()
      }
    val scene = scene(width, height, content)
    var frame = 0L
    scene.render(0)
    val steady = time(warmup = 30, runs = 120) { scene.render(++frame * FRAME_NANOS) }
    scene.close()
    return first to steady
  }

  // --- cold ----------------------------------------------------------------------------------

  private fun StringBuilder.appendCold(corpus: File, names: List<String>, variants: List<String>) {
    val classpath = System.getProperty("rc.aot.classpath") ?: return
    val runs = System.getProperty("rc.aot.coldRuns")?.toInt() ?: 5
    val java = File(System.getProperty("java.home"), "bin/java").absolutePath
    appendLine("## Cold (fresh JVM per run, median of $runs runs, ms)")
    appendLine()
    appendLine(
      "Each run gets all ${names.size} documents, prepares them, then composes and draws one " +
        "frame of each. `documents` is the first part alone: the only part the variants change, " +
        "since the player is the same code. `-Xint` runs it all in the interpreter.",
    )
    appendLine()
    appendLine(
      "| Variant | JIT: documents | JIT: prepare | JIT: first frames | -Xint: documents | -Xint: prepare | -Xint: first frames |",
    )
    appendLine("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for (variant in variants) {
      val cells =
        listOf(emptyList(), listOf("-Xint")).flatMap { flags ->
          val samples =
            (1..runs).map {
              val process =
                ProcessBuilder(
                    listOf(java) +
                      flags +
                      listOf(
                        "-cp",
                        classpath,
                        RcAotColdMain::class.java.name,
                        variant,
                        corpus.path,
                      ) +
                      names,
                  )
                  .redirectErrorStream(true)
                  .start()
              val output = process.inputStream.bufferedReader().readText()
              check(process.waitFor() == 0) { "cold run failed:\n$output" }
              val line = output.lines().last { it.startsWith("RCAOT ") }
              line.removePrefix("RCAOT ").split(' ').map { it.toDouble() }
            }
          (0 until 3).map { i -> samples.map { it[i] }.sorted()[samples.size / 2] }
        }
      appendLine("| `$variant` | " + cells.joinToString(" | ") { "%.1f".format(it) } + " |")
    }
    appendLine()
  }

  // --- size ----------------------------------------------------------------------------------

  private fun StringBuilder.appendSize(corpus: File, names: List<String>, generatedRoot: File) {
    val classesDirs = System.getProperty("rc.aot.classes")?.split(File.pathSeparator).orEmpty()
    val rcBytes = names.sumOf { File(corpus, it).length() }
    appendLine("## Size (all ${names.size} documents)")
    appendLine()
    appendLine(
      "`file` ships the `.rc` files themselves as assets: $rcBytes B, ${deflated(names.map { it to File(corpus, it).readBytes() })} B compressed. " +
        "The compiled variants add classes instead (and the player is shared by all of them). " +
        "DEX is `d8 --release` over the variant's classes alone.",
    )
    appendLine()
    appendLine("| Variant | Kotlin source | Classes | Class files | Jar (deflated) | DEX |")
    appendLine("| --- | ---: | ---: | ---: | ---: | ---: |")
    for (variant in RcAotVariants.compiled.map { it.name } + "direct") {
      val path = "ee/schimke/composeai/rcplayer/aot/sample/$variant"
      val source =
        File(generatedRoot, "$variant/$path").walk().filter { it.isFile }.sumOf { it.length() }
      val classes =
        classesDirs
          .map { File(it, path) }
          .filter { it.isDirectory }
          .flatMap { dir ->
            dir.walk().filter { it.isFile && it.extension == "class" }.toList()
          }
      val classBytes = classes.sumOf { it.length() }
      val jar = deflated(classes.map { it.name to it.readBytes() })
      appendLine(
        "| `$variant` | $source B | ${classes.size} | $classBytes B | $jar B | ${dex(classes)?.let { "$it B" } ?: "n/a"} |",
      )
    }
    appendLine()
  }

  private fun deflated(entries: List<Pair<String, ByteArray>>): Int {
    val bytes = ByteArrayOutputStream()
    ZipOutputStream(bytes).use { zip ->
      for ((name, data) in entries) {
        zip.putNextEntry(ZipEntry(name))
        zip.write(data)
        zip.closeEntry()
      }
    }
    return bytes.size()
  }

  /** The size of the DEX `d8` makes of [classes], or null with no Android SDK. */
  private fun dex(classes: List<File>): Long? {
    val sdk =
      System.getenv("ANDROID_HOME")?.let(::File)?.takeIf { it.isDirectory }
        ?: File("/opt/android-sdk")
    val d8 =
      File(sdk, "build-tools")
        .listFiles()
        ?.sortedDescending()
        ?.map { File(it, "d8") }
        ?.firstOrNull { it.canExecute() } ?: return null
    val out = kotlin.io.path.createTempDirectory("rc-aot-dex").toFile()
    try {
      val process =
        ProcessBuilder(
            listOf(
              d8.path,
              "--release",
              "--min-api",
              "26",
              "--no-desugaring",
              "--output",
              out.path,
            ) + classes.map { it.path },
          )
          .redirectErrorStream(true)
          .start()
      process.inputStream.readBytes()
      if (process.waitFor() != 0) return null
      return out.walk().filter { it.extension == "dex" }.sumOf { it.length() }
    } finally {
      out.deleteRecursively()
    }
  }

  // --- direct ------------------------------------------------------------------------------

  /** The second proof of concept against the player, on the documents it compiles. */
  private fun StringBuilder.appendDirect(corpus: File, names: List<String>) {
    appendLine(
      "## Direct Compose vs the player (${names.size} documents the direct compiler accepts)",
    )
    appendLine()
    appendLine(
      "`player` is `RcComposePlayer` with the optimized document already prepared (no decode, no " +
        "prepare); `direct` is the generated composable. Median µs, after warm-up. Pixel " +
        "difference is the share of pixels differing by more than 24 in a channel.",
    )
    appendLine()
    appendLine(
      "| Document | first frame: player | first frame: direct | frame: player | frame: direct | pixels differ |",
    )
    appendLine("| --- | ---: | ---: | ---: | ---: | ---: |")
    val totals = DoubleArray(4)
    val diffs = RcAotCompare.compare(corpus, names, out = null).associateBy { it.name }
    for (name in names) {
      val optimized = RcAotVariants.named("optimized").build.getValue(name)()
      val (playerFirst, playerFrame) = frames(optimized)
      val (directFirst, directFrame) =
        frames(optimized.header.width, optimized.header.height) {
          RcAotDirect.players.getValue(name)(Modifier.fillMaxSize())
        }
      val cells = listOf(playerFirst, directFirst, playerFrame, directFrame)
      cells.forEachIndexed { i, v -> totals[i] += v }
      appendLine(
        "| `${name.removeSuffix(".rc").take(44)}` | " +
          cells.joinToString(" | ") { us(it) } +
          " | %.2f%% |".format(diffs[name]?.differing ?: Double.NaN),
      )
    }
    appendLine("| **total** | " + totals.joinToString(" | ") { "**${us(it)}**" } + " | |")
    appendLine()
    appendCold(corpus, names, listOf("file", "optimized", "direct"))
  }

  // --- helpers -------------------------------------------------------------------------------

  internal fun scene(width: Int, height: Int, content: @Composable () -> Unit): ImageComposeScene =
    ImageComposeScene(width = width, height = height, density = Density(1f), content = content)

  private fun time(warmup: Int = 300, runs: Int = 300, block: () -> Any?): Double {
    repeat(warmup) { block() }
    val samples =
      LongArray(runs) {
        val start = System.nanoTime()
        block()
        System.nanoTime() - start
      }
    samples.sort()
    return samples[runs / 2] / 1_000.0
  }

  private fun us(micros: Double): String =
    if (micros >= 1_000) "%.2f ms".format(micros / 1_000) else "%.1f".format(micros)

  private const val FRAME_NANOS = 16_666_667L
}

/**
 * One cold run: `RcAotColdMain <variant> <corpus> <names>...` prints `RCAOT <documents ms> <prepare
 * ms> <first frames ms>`.
 */
object RcAotColdMain {
  @JvmStatic
  fun main(args: Array<String>) {
    val variant = args[0]
    val corpus = File(args[1])
    val names = args.drop(2)
    val start = System.nanoTime()
    if (variant == "direct") {
      // No document and nothing to prepare: the composable is the document.
      for (name in names) {
        val header = RcAotDirect.sizes.getValue(name)
        val scene =
          RcAotBenchmarkMain.scene(
            header.first.coerceIn(1, 1024),
            header.second.coerceIn(1, 1024),
          ) {
            RcAotDirect.players.getValue(name)(Modifier.fillMaxSize())
          }
        scene.render(0)
        scene.close()
      }
      println("RCAOT 0 0 ${(System.nanoTime() - start) / 1e6}")
      return
    }
    val documents =
      if (variant == "file") names.map { RcDocumentCodec.decode(File(corpus, it).readBytes()) }
      else {
        val build = RcAotVariants.named(variant).build
        names.map { build.getValue(it)() }
      }
    val documentsDone = System.nanoTime()
    val prepared = documents.map { RcPreparedDocument(it) }
    val prepareDone = System.nanoTime()
    for (document in prepared) {
      val header = document.document.header
      val scene =
        RcAotBenchmarkMain.scene(header.width.coerceIn(1, 1024), header.height.coerceIn(1, 1024)) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      scene.render(0)
      scene.close()
    }
    val framesDone = System.nanoTime()
    println(
      "RCAOT ${(documentsDone - start) / 1e6} ${(prepareDone - documentsDone) / 1e6} " +
        "${(framesDone - prepareDone) / 1e6}",
    )
  }
}
