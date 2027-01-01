plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.jvm")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
  alias(libs.plugins.ksp)
}

// `:rc-reactive-data-sample` — a live list of sessions from a Room database, and the tests of the
// whole path. Not published. See docs/design/RC_REACTIVE_DATA.md.
kotlin {
  compilerOptions {
    optIn.addAll(
      "ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi",
      "ee.schimke.composeai.rcdata.ExperimentalRcStructuredData",
      "ee.schimke.composeai.rcreactive.ExperimentalRcReactiveData",
      "ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi",
      "ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension",
    )
  }
}

dependencies {
  implementation(project(":rc-creation-bridge"))
  implementation(project(":rc-creation-compose-ui"))
  implementation(project(":rc-reactive-data-creation"))
  implementation(project(":rc-reactive-data-compose"))
  implementation(libs.kotlinx.serialization.json)
  implementation(libs.room3.runtime)
  implementation(libs.sqlite.bundled)
  ksp(libs.room3.compiler)
  testImplementation(kotlin("test"))
  testImplementation(libs.jetbrains.compose.ui.test)
  @Suppress("DEPRECATION") testImplementation(compose.desktop.currentOs)
}

// `MeasureTest` runs with `-Prc.reactive.measure=1`.
tasks.withType<Test>().configureEach {
  providers.gradleProperty("rc.reactive.measure").orNull?.let {
    systemProperty("rc.reactive.measure", it)
  }
}
