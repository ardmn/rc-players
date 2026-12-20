import ee.schimke.composeai.buildlogic.RcAotAssetsTask
import ee.schimke.composeai.buildlogic.RcAotSourcesTask

// `:rc-player-aot-benchmark-app` — plays the same documents three ways for an on-device comparison:
//
//   runtime  the `.rc` bytes read from assets and played by `RcComposePlayer`
//   player   the ahead-of-time player mode: bytes compiled in, optimized, still `RcComposePlayer`
//   compose  the ahead-of-time compose mode: plain Compose UI, no player
//
// `:rc-player-aot-benchmark` drives it (startup and scrolling frames per mode). Build-only; never
// published. See rc-player/aot-benchmark/README.md.
plugins {
  id("composeai.base-conventions")
  id("composeai.android-conventions")
  id("com.android.application")
  id("org.jetbrains.kotlin.plugin.compose")
  // The `benchmarkRelease` / `nonMinifiedRelease` variants the benchmarks and profile run against.
  alias(libs.plugins.androidx.baselineprofile)
}

android {
  namespace = "ee.schimke.composeai.rcplayer.aot.benchmark.app"
  defaultConfig {
    applicationId = "ee.schimke.composeai.rcplayer.aot.benchmark.app"
    minSdk = 28
    targetSdk = 37
    versionCode = 1
    versionName = "1.0"
  }
  buildTypes {
    getByName("release") {
      isMinifyEnabled = true
      // Never distributed; debug signing lets the benchmark variants install.
      signingConfig = signingConfigs.getByName("debug")
    }
  }
  kotlin { jvmToolchain(17) }
}

val aotCompiler: Configuration by configurations.creating

val corpus = rootProject.file("scripts/rc-catalog-corpus/corpus")

/**
 * The documents every mode plays: the sample documents the compose mode compiles, so the three
 * modes draw the same thing. Compose mode runs with `--strict`, so a document it stops accepting
 * fails the build rather than quietly leaving the comparison.
 */
val documents =
  listOf(
      "button-filled__ideal__default__compact.rc",
      "checkboxbutton__ideal__default__compact.rc",
      "circularprogressindicator__ideal__complete__192dp.rc",
      "edgebutton__ideal__default__compact.rc",
      "levelindicator__ideal__default__192dp.rc",
      "shape-materialshapes__ideal__soft-boom__compact.rc",
      "titlecard__ideal__default__compact.rc",
    )
    .map { corpus.resolve(it) }

/** Each ahead-of-time mode, as `name to compiler flags`. */
val modes =
  mapOf(
    "player" to listOf("--mode=bytes", "--optimize=true"),
    "compose" to listOf("--mode=direct", "--strict=true"),
  )

val documentPaths = documents.map { it.absolutePath }

androidComponents {
  onVariants { variant ->
    val suffix = variant.name.replaceFirstChar { it.uppercaseChar() }
    modes.forEach { (mode, flags) ->
      val task =
        tasks.register<RcAotSourcesTask>(
          "generateRcAot${mode.replaceFirstChar { it.uppercaseChar() }}$suffix",
        ) {
          description = "Compile the benchmark documents ahead of time ($mode)."
          classpath = aotCompiler
          mainClass.set("ee.schimke.composeai.rcplayer.aot.RcAotMain")
          inputs.files(documents)
          val out = outputDirectory
          val arguments =
            listOf("--package=ee.schimke.composeai.rcplayer.aot.benchmark.app.$mode") +
              flags +
              documentPaths
          argumentProviders.add(
            CommandLineArgumentProvider {
              listOf("--out=${out.get().asFile.absolutePath}") + arguments
            },
          )
        }
      variant.sources.kotlin?.addGeneratedSourceDirectory(task, RcAotSourcesTask::outputDirectory)
    }
    val assets =
      tasks.register<RcAotAssetsTask>("rcAotBenchmarkAssets$suffix") {
        from(documents)
        into(outputDirectory)
      }
    variant.sources.assets?.addGeneratedSourceDirectory(assets, RcAotAssetsTask::outputDirectory)
  }
}

dependencies {
  aotCompiler(project(":rc-player-aot"))

  implementation(project(":rc-player-compose"))
  implementation(libs.androidx.activity.compose)
  implementation(libs.androidx.compose.foundation.cmp)

  // The app's own profile: its generated code included, which is the point of compiling ahead of
  // time. `./gradlew :rc-player-aot-benchmark-app:generateBaselineProfile`.
  baselineProfile(project(":rc-player-aot-benchmark"))
}

baselineProfile {
  // Generated on request; builds package whatever profile was last committed or generated.
  automaticGenerationDuringBuild = false
}
