plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  alias(libs.plugins.androidx.baselineprofile)
}

kotlin {
  // `explicitApi()` — every declaration in this module must state its visibility, and every public
  // declaration must state its return type. The player modules were already written this way by
  // convention (`public` modifiers throughout); this makes the convention a compile error rather
  // than a habit, so a `public` that should have been `internal` can't slip into the published
  // surface. See docs/API_STABILITY.md and #4062.
  explicitApi()
  // Passes vendors' operations through, whatever they are.
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  // `kotlin.time.Instant` and `Clock` are only stable from Kotlin 2.3, and this module is built for
  // the catalog's older `kotlinCoreLibraries`, which already has both.
  sourceSets.all { languageSettings.optIn("kotlin.time.ExperimentalTime") }

  // ABI dump gate. `checkKotlinAbi` (wired into `check` below) diffs the module's real public ABI
  // against the committed dumps in `api/`, so a change to the published surface shows up as a diff
  // in review rather than as a surprise after release. Kotlin's own ABI validation ships in the
  // Kotlin Gradle plugin from 2.2 (still `@ExperimentalAbiValidation` at 2.4), so this needs no
  // extra plugin on the classpath — which is why the player stack gets the gate first rather than
  // waiting for a repo-wide rollout (docs/API_STABILITY.md notes no module had one until now).
  // Three dumps are written: `jvm/<module>.api` and `android/<module>.api` for the two JVM-bytecode
  // targets, and `<module>.klib.api` covering the klib-based targets (Apple + wasmJs) together.
  // Regenerate with `./gradlew updateKotlinAbi`.
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  // Unnamed `jvm()`, not `jvm("desktop")`. This module is published, and the JVM artifact should
  // carry the conventional `-jvm` classifier — the decision `runtimes/slots/build.gradle.kts`
  // already records for a published KMP module. `-desktop` also misnames bytecode that Android
  // resolves perfectly well. The cost is that the source sets are `jvmMain`/`jvmTest` and the test
  // task is `:rc-player-<module>:jvmTest`; nothing in `ci.yml` named the old paths (it runs
  // `allTests`), so the rename is contained to this repo's source layout. See #4063.
  jvm()
  // No `iosX64()`. `:rc-player-compose` cannot declare one — CMP 1.11 dropped the Intel iOS
  // simulator variant (see that module's build comment) — and these three are published as one
  // stack with it. Keeping `iosX64` here would publish a stack that resolves three of its four
  // artifacts on that target and fails on the fourth, which is the worst of the options #4066
  // lists. Native Apple targets are arm64-only; macOS joins the device and simulator below.
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  linuxX64()
  linuxArm64()

  // Android, through AGP's KMP library plugin — see `:rc-player-trace` for the SDK levels.
  android {
    namespace = "ee.schimke.composeai.rcplayer.runtime"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
    // `commonTest` also runs on the Android host JVM, against the SDK's stub `android.jar`.
    withHostTest { isReturnDefaultValues = true }
  }

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-player-protocol"))
      implementation(libs.kotlinx.datetime)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}

// The value-resolution differential fixture. An update run rewrites it, so that run is never up to
// date or cached; a tracked input keeps the cache key relocatable.
abstract class ValueResolutionDifferentialFixture : CommandLineArgumentProvider {
  @get:InputFiles @get:PathSensitive(PathSensitivity.NONE) abstract val fixture: RegularFileProperty

  @get:Input abstract val update: Property<Boolean>

  override fun asArguments(): List<String> =
    listOf(
      "-Drc.valueResolutionDifferential.fixture=${fixture.get().asFile.absolutePath}",
      "-Drc.valueResolutionDifferential.update=${update.get()}",
    )
}

tasks.named<Test>("jvmTest") {
  val updateFixture =
    providers.gradleProperty("rc.valueResolutionDifferential.update").orNull == "true"
  jvmArgumentProviders.add(
    objects.newInstance<ValueResolutionDifferentialFixture>().apply {
      fixture.set(
        rootProject.layout.projectDirectory.file(
          "Tests/RcNativePlayerCoreTests/Fixtures/value-resolution-differential.json",
        ),
      )
      update.set(updateFixture)
    },
  )
  if (updateFixture) doNotTrackState("rewrites the value-resolution differential fixture")
}

// `checkKotlinAbi` is not wired into `check` by the Kotlin Gradle plugin, so an unrecorded surface
// change would pass CI silently. Wire it explicitly — the gate is only worth having if it runs.
tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-runtime",
    displayName = "Remote Compose Player — Runtime",
    description =
      "The Remote Compose interpreter: expression evaluation, animation timelines, layout tree and player state, with no Compose UI dependency.",
  )
}

// Ships the players' baseline profile in the AAR, filtered to this module's package from the one
// corpus collection; see rc-player/baselineprofile/README.md.
baselineProfile {
  filter { include("ee.schimke.composeai.rcplayer.runtime.**") }
  automaticGenerationDuringBuild = false
  saveInSrc = true
}

dependencies { baselineProfile(project(":rc-player-baselineprofile")) }
