plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  id("composeai.maven-publishing")
}

// `:rc-player-aot` — the ahead-of-time compiler for `.rc` documents.
//
// It reads a `.rc` file at build time and writes Kotlin: one object and one `@Composable` function
// per document, so an app plays a document it ships without reading or decoding bytes at runtime,
// and the code that builds it is ordinary app code a baseline profile can cover. See
// docs/design/RC_AOT_PLAYER.md for the options measured and why this one was chosen.
//
// Published so `:rc-player-aot-gradle-plugin` can resolve it in someone else's build: the plugin
// runs `RcAotMain` from this artifact in a separate JVM rather than carrying it on Gradle's own
// classpath. The CLI is the contract the plugin depends on; the Kotlin API is gated like the rest
// of the published stack so a change to it is reviewed.
kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

dependencies {
  implementation(project(":rc-player-protocol"))
  implementation(project(":rc-player-runtime"))
  implementation(project(":rc-player-edit"))
  implementation(kotlin("reflect"))

  testImplementation(kotlin("test"))
}

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-aot",
    displayName = "Remote Compose Player — Ahead-of-Time Compiler",
    description =
      "Compiles .rc documents to Kotlin at build time: a player function per document over the shared Compose player, or plain Compose UI with no player. Run by the rc-player-aot Gradle plugin.",
  )
}

tasks.named<Test>("test") {
  // -Prc.aot.writeFixtures=true rewrites the fixtures `:rc-player-aot-sample` compiles from the
  // documents the tests build.
  systemProperty("rc.aot.writeFixtures", findProperty("rc.aot.writeFixtures") ?: "false")
}
