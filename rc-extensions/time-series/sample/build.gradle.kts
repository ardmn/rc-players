plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.jvm")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-time-series-sample` — a room's temperature, energy by the day and the range of each hour,
// and
// the tests that play them. Not published. See docs/design/RC_TIME_SERIES.md. The sample to read
// first is `TimeSeries` in `:rc-feature-samples`.
kotlin {
  compilerOptions {
    optIn.addAll(
      "ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi",
      "ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi",
      "ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension",
      "ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries",
    )
  }
}

dependencies {
  implementation(project(":rc-creation-compose-ui"))
  implementation(project(":rc-time-series-creation"))
  implementation(project(":rc-time-series-compose"))
  @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
  testImplementation(project(":rc-time-series-edit"))
  testImplementation(project(":rc-player-edit"))
  testImplementation(kotlin("test"))
  testImplementation(libs.jetbrains.compose.ui.test)
}

// Where the tests keep their pictures: `-Prc.time.series.renders=<dir>`.
tasks.withType<Test>().configureEach {
  providers.gradleProperty("rc.time.series.renders").orNull?.let {
    systemProperty("rc.time.series.renders", rootProject.file(it).path)
  }
}
