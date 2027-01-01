plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  id("org.jetbrains.kotlin.plugin.compose")
}

dependencies {
  implementation(project(":rc-player-protocol"))
  testImplementation(project(":rc-player-runtime"))
  // Documents the Kotlin creation API writes, played by AndroidX (`RemoteParticlesStateTest`).
  testImplementation(project(":rc-creation-compose-ui"))
  implementation(libs.compose.remote.core)
  // The Compose compiler, which the tests need, asks for it in `main` too.
  implementation(libs.jetbrains.compose.runtime)
  testImplementation(kotlin("test"))
}

tasks.register<JavaExec>("generateBaselineFixture") {
  description = "Generate a baseline .rc document using the authoritative AndroidX writer."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.compat.GenerateBaselineFixtureKt")
  args(layout.buildDirectory.file("fixtures/androidx-baseline.rc").get().asFile.absolutePath)
  outputs.file(layout.buildDirectory.file("fixtures/androidx-baseline.rc"))
}

tasks.register<JavaExec>("generateLayoutFixture") {
  description = "Generate a layout .rc document using the authoritative AndroidX writer."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.compat.GenerateLayoutFixtureKt")
  args(layout.buildDirectory.file("fixtures/androidx-layout.rc").get().asFile.absolutePath)
  outputs.file(layout.buildDirectory.file("fixtures/androidx-layout.rc"))
}

tasks.register<JavaExec>("generateScrollFixture") {
  description = "Generate a scrolling .rc document using the authoritative AndroidX writer."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.compat.GenerateScrollFixtureKt")
  args(layout.buildDirectory.file("fixtures/androidx-scroll.rc").get().asFile.absolutePath)
  outputs.file(layout.buildDirectory.file("fixtures/androidx-scroll.rc"))
}

tasks.register<JavaExec>("generateComponentValueFixture") {
  description = "Generate a ComponentValue .rc document using the authoritative AndroidX writer."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.compat.GenerateComponentValueFixtureKt")
  args(layout.buildDirectory.file("fixtures/androidx-component-value.rc").get().asFile.absolutePath)
  outputs.file(layout.buildDirectory.file("fixtures/androidx-component-value.rc"))
}

tasks.register<JavaExec>("generateOperationConformanceFixtures") {
  description = "Generate the experimental-operation multi-player corpus with AndroidX writers."
  group = "verification"
  classpath = sourceSets.main.get().runtimeClasspath
  mainClass.set("ee.schimke.composeai.rcplayer.compat.GenerateOperationConformanceFixturesKt")
  val output = layout.buildDirectory.dir("fixtures/operation-conformance")
  args(output.get().asFile.absolutePath)
  outputs.dir(output)
}
