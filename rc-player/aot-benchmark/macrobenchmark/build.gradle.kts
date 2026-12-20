import com.android.build.api.dsl.ManagedVirtualDevice

// `:rc-player-aot-benchmark` — macrobenchmarks of `:rc-player-aot-benchmark-app` on a device: the
// same documents played at runtime, through the ahead-of-time player mode and as ahead-of-time
// Compose UI. Also the app's baseline profile generator, so the generated code is measured
// profiled as well as not.
//
//   ./gradlew :rc-player-aot-benchmark:connectedBenchmarkReleaseAndroidTest
//   ./gradlew :rc-player-aot-benchmark-app:generateBaselineProfile
//
// against a connected device (a physical one for numbers worth quoting), or add
// -Paot.benchmark.gmd=true to let Gradle boot an emulator. Build-only; never published.
plugins {
  id("composeai.base-conventions")
  id("com.android.test")
  alias(libs.plugins.androidx.baselineprofile)
}

android {
  namespace = "ee.schimke.composeai.rcplayer.aot.benchmark"
  compileSdk = 37
  defaultConfig {
    minSdk = 28
    targetSdk = 37
    testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    // An emulator's numbers are for checking the harness, not for comparing modes.
    testInstrumentationRunnerArguments["androidx.benchmark.suppressErrors"] = "EMULATOR"
  }
  targetProjectPath = ":rc-player-aot-benchmark-app"
  kotlin { jvmToolchain(17) }
  testOptions.managedDevices.allDevices {
    create("pixel6Api34", ManagedVirtualDevice::class.java) {
      device = "Pixel 6"
      apiLevel = 34
      systemImageSource = "aosp"
    }
  }
}

baselineProfile {
  val gmd = providers.gradleProperty("aot.benchmark.gmd").orNull == "true"
  if (gmd) managedDevices += "pixel6Api34"
  useConnectedDevices = !gmd
}

dependencies {
  implementation(libs.androidx.test.ext.junit)
  implementation(libs.androidx.test.uiautomator)
  implementation(libs.androidx.benchmark.macro.junit4)
}
