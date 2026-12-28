plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-reactive-data-creation` — the creator's half: follows a database's queries and runs what the
// players ask of it. Not published. See docs/design/RC_REACTIVE_DATA.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcdata.ExperimentalRcStructuredData")
    languageSettings.optIn("ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-reactive-data"))
      api(project(":rc-structured-data-creation"))
      implementation(libs.kotlinx.coroutines.core)
    }
  }
}
