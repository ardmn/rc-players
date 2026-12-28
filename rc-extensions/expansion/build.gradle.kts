plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-extension-expansion` — containers of an extension that repeat their content over what the
// host
// holds, each copy keeping its ids and state by its key. It is made of the hooks any extension has:
// the player and the runtime know nothing of it. No Compose. Not published. See
// docs/design/RC_OEM_EXTENSIONS.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  // For rc-tools, whose native program flattens a document with structured data.
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies { api(project(":rc-player-runtime")) }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
