plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  alias(libs.plugins.kotlin.jvm)
}

// `:rc-player-aot` — the ahead-of-time compiler for `.rc` documents. Build-only, never published.
//
// It reads a `.rc` file at build time and writes Kotlin: one object and one `@Composable` function
// per document, so an app plays a document it ships without reading or decoding bytes at runtime,
// and the code that builds it is ordinary app code a baseline profile can cover. See
// docs/design/RC_AOT_PLAYER.md for the options measured and why this one was chosen.
dependencies {
  implementation(project(":rc-player-protocol"))
  implementation(project(":rc-player-runtime"))
  implementation(project(":rc-player-edit"))
  implementation(kotlin("reflect"))

  testImplementation(libs.junit)
  testImplementation(kotlin("test"))
}
