plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  alias(libs.plugins.kotlin.jvm)
  alias(libs.plugins.compose.multiplatform)
  alias(libs.plugins.compose.compiler)
}

// `:rc-player-aot-sample` — compiles catalog-corpus documents with `:rc-player-aot`, once per way
// of
// compiling them, and measures the results against loading the same `.rc` files at runtime.
// Never published. See docs/design/RC_AOT_PLAYER.md.
//
//   ./gradlew :rc-player-aot-sample:test              # every compiled document is the original
//   ./gradlew :rc-player-aot-sample:rcAotBenchmark    # warm, cold and size numbers

val aotCompiler: Configuration by configurations.creating

dependencies {
  aotCompiler(project(":rc-player-aot"))

  implementation(project(":rc-player-compose"))
  implementation(project(":rc-player-protocol"))
  implementation(project(":rc-player-runtime"))
  implementation(project(":rc-player-edit"))

  @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
  @Suppress("DEPRECATION") implementation(compose.runtime)
  @Suppress("DEPRECATION") implementation(compose.foundation)
  @Suppress("DEPRECATION") implementation(compose.ui)

  testImplementation(libs.junit)
  testImplementation(kotlin("test"))
}

val corpus = rootProject.file("scripts/rc-catalog-corpus/corpus")

/**
 * The documents every variant compiles: small and large, layout and canvas, static and animated.
 */
val documents =
  listOf(
      "appcard__ideal__default__compact.rc",
      "titlecard__ideal__default__compact.rc",
      "button-filled__ideal__default__compact.rc",
      "checkboxbutton__ideal__default__compact.rc",
      "edgebutton__ideal__default__compact.rc",
      "slider__ideal__default__compact.rc",
      "levelindicator__ideal__default__192dp.rc",
      "circularprogressindicator__ideal__complete__192dp.rc",
      "stepper__ideal__icon__compact.rc",
      "shape-materialshapes__ideal__soft-boom__compact.rc",
    )
    .map { corpus.resolve(it) }
    .let { sample ->
      // -Prc.aot.all=true compiles the whole corpus instead: the check that the compiler writes
      // every document the codec reads. Slow (hundreds of files per variant), so not the default.
      if (findProperty("rc.aot.all") == "true")
        corpus.listFiles { f -> f.extension == "rc" }!!.sorted()
      else sample
    }

/** Each way of compiling a document, as `name to compiler flags`. */
val variants =
  mapOf(
    "bytes" to listOf("--mode=bytes", "--optimize=false"),
    "bytesopt" to listOf("--mode=bytes", "--optimize=true"),
    "document" to listOf("--mode=document", "--optimize=false"),
    "optimized" to listOf("--mode=document", "--optimize=true"),
    // The second proof of concept: straight to Compose, no player. Documents it cannot compile are
    // left out and listed in build/generated/rcAot/direct/rc-aot-direct-coverage.txt.
    "direct" to listOf("--mode=direct"),
  )

val generatedRoot = layout.buildDirectory.dir("generated/rcAot")

val generateTasks = variants.map { (variant, flags) ->
  tasks.register<JavaExec>("generateRcAot${variant.replaceFirstChar { it.uppercaseChar() }}") {
    description = "Compile the sample documents ahead of time ($variant)."
    group = "build"
    classpath = aotCompiler
    mainClass.set("ee.schimke.composeai.rcplayer.aot.RcAotMain")
    val out = generatedRoot.map { it.dir(variant) }
    inputs.files(documents)
    inputs.files(aotCompiler)
    outputs.dir(out)
    args(
      listOf(
        "--package=ee.schimke.composeai.rcplayer.aot.sample.$variant",
        "--out=${out.get().asFile.absolutePath}",
      ) + flags + documents.map { it.absolutePath },
    )
  }
}

kotlin.sourceSets.named("main") {
  generateTasks.forEach { task -> kotlin.srcDir(task.map { it.outputs.files.singleFile }) }
}

val benchmarkArgs = listOf(corpus.absolutePath) + documents.map { it.name }

tasks.register<JavaExec>("rcAotBenchmark") {
  description = "Measure the ahead-of-time variants against runtime-loaded .rc files."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.aot.sample.RcAotBenchmarkMain")
  val out = layout.buildDirectory.dir("benchmark").get().asFile
  args(listOf(out.absolutePath, generatedRoot.get().asFile.absolutePath) + benchmarkArgs)
  systemProperty("rc.aot.classpath", sourceSets.main.get().runtimeClasspath.asPath)
  systemProperty("rc.aot.classes", sourceSets.main.get().output.classesDirs.asPath)
  (findProperty("rc.aot.coldRuns") as String?)?.let { systemProperty("rc.aot.coldRuns", it) }
  (findProperty("rc.aot.sections") as String?)?.let { systemProperty("rc.aot.sections", it) }
}

tasks.named<Test>("test") {
  systemProperty("rc.aot.corpus", corpus.absolutePath)
  systemProperty("rc.aot.documents", documents.joinToString(",") { it.name })
}

tasks.register<JavaExec>("rcAotCompare") {
  description = "Draw each directly compiled document beside the player's drawing of it."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.aot.sample.RcAotCompareMain")
  args(listOf(layout.buildDirectory.dir("compare").get().asFile.absolutePath) + benchmarkArgs)
}

tasks.named<JavaExec>("rcAotCompare") {
  // -Prc.aot.all=true compares every document the direct compiler accepted.
  if (findProperty("rc.aot.all") == "true") {
    setArgs(
      listOf(layout.buildDirectory.dir("compare").get().asFile.absolutePath, corpus.absolutePath) +
        documents.map { it.name },
    )
  }
}
