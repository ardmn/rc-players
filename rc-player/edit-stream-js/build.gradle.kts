plugins {
  id("composeai.base-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-player-edit-stream-js` — `:rc-player-edit-stream`'s replay, built to a Wasm module a browser
// page loads beside the TypeScript player: the page hands it each edit list and gets the next
// document's bytes back, for the TypeScript player to load. The replay is the same Kotlin the
// players run, so the browser cannot drift from it. See docs/design/RC_EDIT_STREAM.md.
kotlin {
  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class)
  wasmJs {
    outputModuleName.set("rcEdits")
    browser()
    binaries.executable()
  }

  sourceSets {
    wasmJsMain.dependencies { implementation(project(":rc-player-edit-stream")) }
  }
}

val optimizedEdits =
  tasks.named<org.jetbrains.kotlin.gradle.targets.wasm.binaryen.BinaryenExec>(
    "compileProductionExecutableKotlinWasmJsOptimize",
  )

// As `:rc-player-wasm`'s: Binaryen's inputs and output are fully declared.
optimizedEdits.configure {
  outputs.cacheIf("Binaryen's inputs and output are fully declared") { true }
}

tasks.register<Sync>("wasmEditsDist") {
  description = "Assemble and size-check the optimized edit-stream replay Wasm module."
  group = "distribution"
  dependsOn("wasmJsProductionExecutableCompileSync")
  from(optimizedEdits.flatMap { it.outputDirectory }) { exclude("*.map", "custom-formatters.js") }
  into(layout.buildDirectory.dir("wasmEditsDist"))
  // Ratchet, not a target: an unintended jump fails the build.
  inputs.property(
    "maximumDistributionBytes",
    providers.gradleProperty("rcEditsWasmMaxBytes").orElse("1000000"),
  )
  doLast {
    val maximumBytes = inputs.properties.getValue("maximumDistributionBytes").toString().toLong()
    val actualBytes = destinationDir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    check(actualBytes <= maximumBytes) {
      "Edit-stream Wasm distribution is $actualBytes bytes; budget is $maximumBytes bytes " +
        "(override deliberately with -PrcEditsWasmMaxBytes=<bytes>)"
    }
    logger.lifecycle("Edit-stream Wasm distribution: $actualBytes / $maximumBytes bytes")
  }
}

// What `:rc-player-edit-stream-js-dist` packages: the optimized module, handed over as a directory.
configurations.consumable("wasmEditsDistElements") {
  attributes { attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage::class.java, "rc-edits-wasm")) }
  outgoing.artifact(tasks.named<Sync>("wasmEditsDist").map { it.destinationDir }) {
    builtBy(tasks.named("wasmEditsDist"))
  }
}
