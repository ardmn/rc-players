plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  alias(libs.plugins.compose.multiplatform)
  alias(libs.plugins.compose.compiler)
}

// `:rc-player-demos` — runnable examples of the things a host has to supply itself.
//
// Nothing here publishes. The player draws a `Custom` component only if the host registers a
// renderer for its config name (`RcCustomComponentRegistry`), which makes custom components the one
// part of the stack a consumer cannot learn from the published API alone: the interesting half is
// the host's. These demos are that half, written the way a consumer would write it, and they double
// as the regression tests for the two directions a custom component runs in — reading document
// state (`SupportSpannableString`) and writing back to it (the editable text field).
//
// `./gradlew :rc-player-demos:run` opens them in a desktop window; the `@Preview` functions render
// in the IDE; `RcDemoRenderTest` rasterizes both headless, which is what CI exercises and what the
// committed PNGs under `renders/` come from.

dependencies {
  implementation(project(":rc-player-compose"))
  implementation(project(":rc-player-protocol"))
  implementation(project(":rc-player-runtime"))
  // The live presentation: a creator composing slides, streamed to the player.
  implementation(project(":rc-creation-bridge"))
  implementation(project(":rc-creation-compose-ui"))

  @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
  @Suppress("DEPRECATION") implementation(compose.runtime)
  @Suppress("DEPRECATION") implementation(compose.foundation)
  @Suppress("DEPRECATION") implementation(compose.ui)
  implementation(libs.jetbrains.compose.components.ui.tooling.preview)

  // Two captured screens combined into one switcher (`combineAsStates`), as a deck's edits are.
  testImplementation(project(":rc-player-edit"))
  testImplementation(kotlin("test"))
  testImplementation(libs.jetbrains.compose.ui.test)
}

tasks.register<JavaExec>("run") {
  description = "Open the custom-component demos in a desktop window."
  group = "application"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.demos.RcDemoMainKt")
}

tasks.register<JavaExec>("runLivePresentation") {
  description = "Open the live presentation: slides composed live, changes animated by the player."
  group = "application"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.demos.RcLivePresentationMainKt")
}

tasks.register<JavaExec>("writeEditableTextFixture") {
  description = "Write the editable custom-component demo as a .rc fixture."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.demos.RcDemoFixtureMainKt")
  val output =
    providers
      .gradleProperty("rc.demo.output")
      .orElse(
        layout.buildDirectory.file("fixtures/editable-text.rc").map { it.asFile.absolutePath },
      )
  // The deferred-density fixture rides along with the same task: it is generated the same way, from
  // the same document set, and a consumer that regenerates one should not be able to leave the
  // other stale.
  val hostDensityOutput =
    providers
      .gradleProperty("rc.demo.host-density.output")
      .orElse(layout.buildDirectory.file("fixtures/host-density.rc").map { it.asFile.absolutePath })
  argumentProviders.add(
    org.gradle.process.CommandLineArgumentProvider {
      listOf(output.get(), hostDensityOutput.get())
    },
  )
}

tasks.register<JavaExec>("writeSwiftCustomComponentFixtures") {
  description = "Write the native Swift custom-component showcase documents."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.demos.RcDemoFixtureMainKt")
  val fixtureDirectory = layout.buildDirectory.dir("fixtures")
  val editableOutput = fixtureDirectory.map { it.file("editable-text.rc").asFile.absolutePath }
  val densityOutput = fixtureDirectory.map { it.file("host-density.rc").asFile.absolutePath }
  val controlsOutput =
    providers
      .gradleProperty("rc.demo.swift-controls.output")
      .orElse(fixtureDirectory.map { it.file("swift-controls.rc").asFile.absolutePath })
  val pulseOutput =
    providers
      .gradleProperty("rc.demo.swift-pulse.output")
      .orElse(fixtureDirectory.map { it.file("swift-pulse.rc").asFile.absolutePath })
  val chartOutput =
    providers
      .gradleProperty("rc.demo.swift-chart.output")
      .orElse(fixtureDirectory.map { it.file("swift-chart.rc").asFile.absolutePath })
  argumentProviders.add(
    org.gradle.process.CommandLineArgumentProvider {
      listOf(
        editableOutput.get(),
        densityOutput.get(),
        controlsOutput.get(),
        pulseOutput.get(),
        chartOutput.get(),
      )
    },
  )
}
