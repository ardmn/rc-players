plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-part-visibility-edit` — takes the reports of what is visible out of a document. Not
// published. See docs/design/RC_EXTENSION_LOWERING.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
    languageSettings.optIn("ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-part-visibility"))
      api(project(":rc-extension-lowering"))
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
