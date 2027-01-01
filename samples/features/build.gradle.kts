plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.jvm")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-feature-samples` — one file for each new feature, to read from top to bottom. Not published.
// `./gradlew :rc-feature-samples:run -Psample=StructuredData` opens one in a window.
kotlin {
  compilerOptions {
    optIn.addAll(
      "ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi",
      "ee.schimke.composeai.rcdata.ExperimentalRcStructuredData",
      "ee.schimke.composeai.rcreactive.ExperimentalRcReactiveData",
      "ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia",
      "ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText",
      "ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi",
      "ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension",
      "ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries",
      "ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility",
    )
  }
}

dependencies {
  implementation(project(":rc-creation-bridge"))
  implementation(project(":rc-creation-compose-ui"))
  implementation(project(":rc-extension-expansion"))
  implementation(project(":rc-part-visibility-creation"))
  implementation(project(":rc-part-visibility-compose"))
  implementation(project(":rc-live-media-creation"))
  implementation(project(":rc-live-media-compose"))
  implementation(project(":rc-localised-text-creation"))
  implementation(project(":rc-localised-text-compose"))
  implementation(project(":rc-reactive-data-creation"))
  implementation(project(":rc-reactive-data-compose"))
  implementation(project(":rc-time-series-creation"))
  implementation(project(":rc-time-series-compose"))
  @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
  testImplementation(kotlin("test"))
  testImplementation(libs.jetbrains.compose.ui.test)
}

tasks.register<JavaExec>("run") {
  description = "Open the sample named by -Psample in a desktop window."
  group = "application"
  classpath = sourceSets.main.get().runtimeClasspath
  val sample = providers.gradleProperty("sample").orElse("StructuredData")
  mainClass.set(sample.map { "ee.schimke.composeai.rcsamples.${it}Kt" })
}

// Where `SamplesTest` keeps its pictures: `-Prc.samples.renders=<dir>`.
tasks.withType<Test>().configureEach {
  providers.gradleProperty("rc.samples.renders").orNull?.let {
    systemProperty("rc.samples.renders", rootProject.file(it).path)
  }
}
