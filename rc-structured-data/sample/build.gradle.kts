plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.jvm")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
  alias(libs.plugins.kotlin.serialization)
}

// `:rc-structured-data-sample` — one card over JSON (Moshi), protobuf (kotlinx.serialization) and
// XML, with each library's own annotations saying where a property is. Not published. See
// docs/design/RC_STRUCTURED_DATA.md.
//
// `./gradlew :rc-structured-data-sample:run` opens it in a desktop window beside its data, which
// can
// be edited in each format.
kotlin {
  compilerOptions {
    optIn.addAll(
      "ee.schimke.composeai.rcdata.ExperimentalRcStructuredData",
      "ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi",
      "ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension",
      "kotlinx.serialization.ExperimentalSerializationApi",
    )
  }
}

dependencies {
  implementation(project(":rc-creation-bridge"))
  implementation(project(":rc-creation-compose-ui"))
  implementation(project(":rc-structured-data-creation"))
  implementation(project(":rc-structured-data-compose"))
  implementation(kotlin("reflect"))
  implementation(libs.kotlinx.serialization.json)
  implementation(libs.kotlinx.serialization.protobuf)
  implementation(libs.moshi.kotlin)
  @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
  testImplementation(kotlin("test"))
  testImplementation(libs.jetbrains.compose.ui.test)
}

tasks.register<JavaExec>("run") {
  description = "Open the order card in a desktop window, beside its data to edit."
  group = "application"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcdata.sample.OrderEditorMainKt")
}

// Where `OrderCardTest` keeps its pictures: `-Prc.structured.data.renders=<dir>`.
tasks.withType<Test>().configureEach {
  providers.gradleProperty("rc.structured.data.renders").orNull?.let {
    systemProperty("rc.structured.data.renders", rootProject.file(it).path)
  }
  // Has `OrderCardFileTest` write `order-card.rc`: `-Prc.structured.data.update=true`.
  providers.gradleProperty("rc.structured.data.update").orNull?.let {
    systemProperty("rc.structured.data.update", it)
  }
  inputs.files("order-card.rc").withPropertyName("orderCard")
}
