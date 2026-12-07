plugins {
  id("composeai.base-conventions")
  alias(libs.plugins.kotlin.jvm)
  id("composeai.maven-publishing")
}

// `:rc-player-edit-stream-js`'s optimized Wasm module, as a Maven artifact: a page that plays with
// the TypeScript player loads it to replay edit lists, and Gradle is how the hosts that serve such
// a page (android-simulator's service) resolve their assets. As `remote-compose-player-js-dist`.

val wasmEdits = configurations.dependencyScope("wasmEdits")

// A plain project path, so the publish plan sees the edge; the attribute below selects
// `wasmEditsDistElements`, the one variant there with that usage.
dependencies { wasmEdits(project(":rc-player-edit-stream-js")) }

val wasmEditsFiles =
  configurations.resolvable("wasmEditsFiles") {
    extendsFrom(wasmEdits.get())
    attributes {
      attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage::class.java, "rc-edits-wasm"))
    }
  }

val jsDistZip =
  tasks.register<Zip>("jsDistZip") {
    description = "Packages the edit-stream replay Wasm module for publication."
    group = "distribution"
    from(wasmEditsFiles)
    archiveBaseName.set("rc-player-edit-stream-js")
    archiveClassifier.set("dist")
  }

configurations.consumable("jsDistElements") {
  attributes {
    attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage::class.java, Usage.JAVA_RUNTIME))
    attribute(Category.CATEGORY_ATTRIBUTE, objects.named(Category::class.java, Category.LIBRARY))
  }
}

artifacts { add("jsDistElements", jsDistZip) }

(components["java"] as AdhocComponentWithVariants).addVariantsFromConfiguration(
  configurations["jsDistElements"],
) {
  mapToMavenScope("runtime")
}

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-edit-stream-js-dist",
    displayName = "Remote Compose Player — Edit Stream replay (browser Wasm module)",
    description =
      "The edit stream's replay built to a browser Wasm module (rcEdits.mjs, rcEdits.wasm): a page applies each edit list to get the next Remote Compose document's bytes for the TypeScript player. Published so tooling can stage it as a static asset.",
  )
}
