import java.security.MessageDigest
import org.gradle.api.tasks.Optional

plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  alias(libs.plugins.androidx.baselineprofile)
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

kotlin {
  // `explicitApi()` — every declaration in this module must state its visibility, and every public
  // declaration must state its return type. The player modules were already written this way by
  // convention (`public` modifiers throughout); this makes the convention a compile error rather
  // than a habit, so a `public` that should have been `internal` can't slip into the published
  // surface. See docs/API_STABILITY.md and #4062.
  explicitApi()
  // The module's own experimental API is used freely inside it; callers opt in.
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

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

  // No `iosX64()` here, unlike the rest of the `:rc-player-*` stack (`trace`, `runtime`,
  // `protocol`), which still publishes it. This module is the only one that depends on Compose
  // Multiplatform, and CMP 1.11 stopped publishing the Intel-iOS-simulator variant: 1.10.3 shipped
  // the legacy `uikitX64`/`uikitArm64`/`uikitSimArm64` triple, while 1.11.x replaced it with
  // `iosArm64` + `iosSimulatorArm64` only. Declaring `iosX64()` against 1.11.x therefore fails
  // resolution outright ("Couldn't resolve dependency 'org.jetbrains.compose.runtime:runtime' in
  // 'iosMain' for all target platforms") rather than degrading. Device (`iosArm64`) and the
  // Apple-silicon simulator (`iosSimulatorArm64`) are the targets that still exist; the non-Compose
  // siblings dropped theirs so the published stack has one target set (#4066). Native macOS is
  // available for Apple silicon through the experimental `macosArm64` artifacts in 1.11.1.
  //
  // The three frameworks are collected into an XCFramework so Swift can consume them — see
  // `rcPlayerXcframeworkZip` below and #4068. `XCFramework(...)` registers
  // `assemble{Debug,Release}RcComposePlayerXCFramework`; nothing else changes about how the
  // frameworks themselves are built.
  val xcframework =
    org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFrameworkConfig(project, "RcComposePlayer")
  listOf(iosArm64(), iosSimulatorArm64(), macosArm64()).forEach { target ->
    target.binaries.framework {
      baseName = "RcComposePlayer"
      isStatic = true
      // Export the rest of the stack into the framework. Without this, Kotlin/Native prefixes every
      // type that arrives from a transitive module with the module's own name — a Swift consumer
      // sees `Rc_player_runtimeRcPlayerEvent` and `Rc_player_protocolRcDocument` in the callbacks
      // and parameters it actually has to name. Exporting is only legal because each module already
      // depends on the next with `api`, which is what those declarations were for.
      export(project.dependencies.project(":rc-player-runtime"))
      export(project.dependencies.project(":rc-player-protocol"))
      export(project.dependencies.project(":rc-player-trace"))
      xcframework.add(this)
    }
  }

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class)
  wasmJs {
    browser()
    // Compose UI tests use webpack to load Skiko, which requires an executable target.
    binaries.executable()
  }

  // Android, through AGP's KMP library plugin — see `:rc-player-trace` for the SDK levels. Compose
  // on Android draws through `android.graphics`, not Skiko, so the few primitives common Compose
  // lacks (conics, path measuring, raw bitmaps, runtime shaders) have an `androidMain` actual; the
  // other targets share one Skia implementation in `skikoMain` (the group below).
  android {
    namespace = "ee.schimke.composeai.rcplayer.compose"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
    // Robolectric host tests (`androidHostTest`) draw documents through `android.graphics` with
    // `@GraphicsMode(NATIVE)` — the only place the Android actuals actually render. They need the
    // merged manifest (for the test activity), hence Android resources.
    withHostTest { isIncludeAndroidResources = true }
  }

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalKotlinGradlePluginApi::class)
  applyDefaultHierarchyTemplate {
    common {
      group("skiko") {
        withJvm()
        withWasmJs()
        withApple()
      }
    }
  }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-player-runtime"))
      // `RcLiveDocument` takes changesets and applies them to the document it shows.
      api(project(":rc-player-edit-stream"))
      // `api`, not `implementation`, for the two that appear in this module's public surface —
      // the ABI dump names `androidx.compose.runtime` (`Composer`, `SnapshotStateMap`) and
      // `androidx.compose.ui` (`Modifier`, `Color`, `FontFamily`, `FontVariation.Settings`) in
      // `RcComposePlayer`'s signature. A consumer needs both on its *compile* classpath to call it,
      // and a published POM that records them as runtime-scope would compile fine for a Compose app
      // that happens to depend on them anyway and fail for one that does not. `compose.foundation`
      // is genuinely internal — nothing from it reaches the surface — so it stays `implementation`.
      @Suppress("DEPRECATION") api(compose.runtime)
      @Suppress("DEPRECATION") api(compose.ui)
      @Suppress("DEPRECATION") implementation(compose.foundation)
      // `compose.animation` for `SharedTransitionLayout` / `AnimatedContent`, which drive the
      // `StateLayout` switch (see `RcSharedElements.kt`). Nothing from it reaches this module's
      // public surface, so `implementation` like foundation — foundation already pulls the
      // artifact in transitively, and declaring it is what keeps that an accident rather than a
      // dependency this module relies on silently.
      @Suppress("DEPRECATION") implementation(compose.animation)
      implementation(libs.coil.compose)
      implementation(libs.coil.network.ktor)
      // `rememberCoilRcImageLoader(httpClient)` takes the app's Ktor client, so its type is public.
      api(libs.ktor.client.core)
    }
    commonTest.dependencies {
      implementation(kotlin("test"))
      // `runTest` only — `RcManifestTypefaceLoader.load` suspends, and its rules have to be
      // asserted on every target, not just the browser (#4061). Test-scope, so it never reaches a
      // consumer's POM.
      implementation(libs.kotlinx.coroutines.test)
    }
    // The Ktor engine behind coil-network-ktor3, which fetches a document's remote images through
    // the app's `SingletonImageLoader`. Its `HttpClient()` takes whichever engine the classpath
    // offers, so the player declares exactly one per platform, the platform's own: OkHttp on
    // Android and the JVM (most apps there already ship it, and a second engine beside it makes
    // the choice arbitrary for the app's own Ktor clients too), Darwin on Apple, the browser's
    // fetch on Wasm. OkHttp 5's Android artifact needs compileSdk 37, which the player already
    // does for Compose 1.12.
    //
    // `RcGoogleFontsTypefaceLoader`'s on-device path: Compose's GMS downloadable fonts. The shared
    // Google Fonts cache is read directly (`RcSharedFontCache`) rather than through
    // `data-fonts-google`.
    androidMain.dependencies {
      implementation(libs.androidx.compose.ui.text.google.fonts.cmp)
      implementation(libs.ktor.client.okhttp)
    }
    jvmMain.dependencies { implementation(libs.ktor.client.okhttp) }
    iosMain.dependencies { implementation(libs.ktor.client.darwin) }
    macosMain.dependencies { implementation(libs.ktor.client.darwin) }
    wasmJsMain.dependencies { implementation(libs.ktor.client.js) }
    named("androidHostTest").dependencies {
      implementation(libs.robolectric)
      implementation(libs.junit)
      implementation(libs.androidx.compose.ui.test.junit4.cmp)
      implementation(libs.androidx.compose.ui.test.manifest.cmp)
    }
    // `RcLiveDocument` is measured on `:rc-player-edit`'s edit-stream sequences, written by
    // AndroidX's writer as a streaming host writes each frame.
    getByName("jvmTest").kotlin.srcDir("../edit/src/jvmTestScenarios/kotlin")
    jvmTest.dependencies {
      implementation(libs.compose.remote.creation.core)
      @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
      implementation(libs.jetbrains.compose.ui.test)
      // `RcHttpEngineTest`: a document's image fetched through the app's injected Ktor client.
      implementation(libs.ktor.client.mock)
      // Test-only: renders `rc-player-edit`'s rewrites beside the documents they came from, so a
      // rewrite that claims to draw the same thing is held to it pixel for pixel.
      implementation(project(":rc-player-edit"))
      // `RcScrollMetricsReferenceTest`: reads the scroll readouts it shares with the native Swift
      // player's tests from one JSON file.
      implementation(libs.kotlinx.serialization.json)
    }
  }
}

// `checkKotlinAbi` is not wired into `check` by the Kotlin Gradle plugin, so an unrecorded surface
// change would pass CI silently. Wire it explicitly — the gate is only worth having if it runs.
tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-compose",
    displayName = "Remote Compose Player — Compose Multiplatform",
    description =
      "RcComposePlayer, a Compose Multiplatform renderer for Remote Compose (.rc) documents on Android, JVM, wasmJs, iOS and macOS.",
  )
}

// --- Swift distribution (#4068) -------------------------------------------------------------
//
// `assembleRcComposePlayerReleaseXCFramework` (registered by the `XCFrameworkConfig` above) puts
// `RcComposePlayer.xcframework` under `build/XCFrameworks/release`. Swift Package Manager consumes
// a *zip* of that, addressed by URL and pinned by a SHA-256 checksum, so the packaging step is part
// of the build rather than something the release workflow improvises.
//
// The zip is built reproducibly — no file timestamps, stable entry order — because the checksum in
// `Package.swift` has to match the bytes a consumer downloads. A zip that differs run-to-run would
// make every re-run of the release job produce a `Package.swift` that no longer matches the asset
// already uploaded.
// Hand the evidence generator its output directory, on the same convention
// `third_party/rc-embedded-player` uses for `rc.embedded.output`: a Gradle property rather than
// ambient env, so the run is reproducible from the command line, and absent it the generator skips
// so `check` neither writes files nor goes red.
//
//   ./gradlew :rc-player-compose:jvmTest --rerun --tests '*RcTextOnCircleRenderTest*' \
//     -Prc.textOnCircle.out=<abs dir>
//
// `rc.cmp.input` / `rc.cmp.output` ride the same convention for `RcCmpRenderHarness`, and are
// spelled to match `third_party/rc-embedded-player`'s `rc.embedded.input` / `rc.embedded.output`
// deliberately: the three lanes are staged from one directory and diffed against each other, so
// the only thing that should differ between the two invocations is which player runs.
//
//   ./gradlew :rc-player-compose:jvmTest --rerun --tests '*RcCmpRenderHarness*' \
//     -Prc.cmp.input=<abs dir> -Prc.cmp.output=<abs dir>
//
// `rc.cmpandroid.*` is the same lane on the other host: `RcCmpAndroidRenderHarness` runs this
// player under Robolectric, so the wall can carry a `cmp-android` column beside `cmp-jvm` and a
// difference between the two is Android's own text and canvas stack rather than the interpreter.
//
//   ./gradlew :rc-player-compose:testAndroidHostTest --rerun \
//     --tests '*RcCmpAndroidRenderHarness*' \
//     -Prc.cmpandroid.input=<abs dir> -Prc.cmpandroid.output=<abs dir>
// The Android host test task runs only the Robolectric suite (`androidHostTest`). `commonTest`
// still compiles for Android — that is the check it is useful for — but its Compose-touching tests
// assume a real graphics stack, which on the Android host exists only under Robolectric's
// `@RunWith`; common code cannot carry that annotation. The same tests run on the JVM, wasm and
// Apple targets.
tasks
  .matching { it.name == "testAndroidHostTest" }
  .configureEach {
    (this as Test).filter {
      includeTestsMatching("*.RcAndroid*")
      // The `cmp-android` rc-compare lane. Named for its sibling harnesses
      // (`RcCmpRenderHarness` on the JVM, `RcEmbeddedRenderHarness` and
      // `RcViewPlayerRenderHarness` on the AndroidX lanes) rather than for this filter, so it is
      // admitted by name instead of being renamed into the `RcAndroid*` prefix the filter uses to
      // pick the Robolectric suite out of `commonTest`.
      includeTestsMatching("*.RcCmpAndroidRenderHarness")
    }
  }

tasks.withType<Test>().configureEach {
  (project.findProperty("rc.textOnCircle.out") as String?)?.let {
    systemProperty("rc.textOnCircle.out", it)
  }
  for (name in
    listOf(
      "rc.cmp.input",
      "rc.cmp.output",
      "rc.cmp.fonts",
      "rc.cmpandroid.input",
      "rc.cmpandroid.output",
      "rc.cmpandroid.fonts",
      "rc.bitmapFilter.out",
      "rc.imageLoader.out",
      "rc.conic.out",
      "rc.loop.out",
      "rc.android.out",
      "rc.android.settleFrames",
      "rc.textImages.out",
      "rc.bitmapFonts.out",
      "rc.canvasPathText.out",
      "rc.measureVersion.out",
    )) {
    (project.findProperty(name) as String?)?.let { systemProperty(name, it) }
  }
}

// A differential test's fixture, outside the test resources, is a tracked input so a hand edit
// reruns the check; a file collection so a missing fixture still runs (and fails) it.
abstract class DifferentialTestArguments : CommandLineArgumentProvider {
  @get:InputFiles
  @get:PathSensitive(PathSensitivity.NONE)
  abstract val fixture: ConfigurableFileCollection

  @get:Input abstract val fixtureProperty: Property<String>

  /** The `-D` argument that tells a test to rewrite its fixture; absent when it only replays it. */
  @get:Input @get:Optional abstract val updateArgument: Property<String>

  override fun asArguments(): List<String> =
    listOfNotNull(
      "-D${fixtureProperty.get()}=${fixture.singleFile.absolutePath}",
      updateArgument.orNull,
    )
}

// Read by RcNamedValueDifferentialTest under the same names; a drift fails it as unset.
val namedValueFixtureProperty = "rc.namedValueDifferential.fixture"
val namedValueUpdateProperty = "rc.namedValueDifferential.update"

// Read by RcCreationDifferentialTest, which only replays the fixture the Swift suite writes.
val creationFixtureProperty = "rc.creationDifferential.fixture"

tasks.named<Test>("jvmTest") {
  fun addDifferential(
    fixturePath: String,
    fixtureProperty: String,
    updateProperty: String? = null,
  ): Boolean {
    val regenerateFixture = updateProperty?.let { providers.gradleProperty(it).orNull == "true" }
    jvmArgumentProviders.add(
      objects.newInstance<DifferentialTestArguments>().apply {
        fixture.from(rootProject.layout.projectDirectory.file(fixturePath))
        this.fixtureProperty.set(fixtureProperty)
        regenerateFixture?.let { updateArgument.set("-D$updateProperty=$it") }
      },
    )
    return regenerateFixture == true
  }
  val regenerateNamedValues =
    addDifferential(
      "Tests/RcComposePlayerSwiftUITests/Fixtures/named-value-differential.json",
      namedValueFixtureProperty,
      namedValueUpdateProperty,
    )
  addDifferential(
    "Tests/RcNativePlayerCoreTests/Fixtures/creation-kotlin-differential.json",
    creationFixtureProperty,
  )
  // The update run writes its own input, so it is never up to date or taken from the cache.
  if (regenerateNamedValues) doNotTrackState("rewrites the named-value differential fixture")
}

val rcPlayerXcframeworkZip =
  tasks.register<Zip>("rcPlayerXcframeworkZip") {
    description = "Package the Apple XCFramework as a Swift Package Manager binary target."
    group = "distribution"
    dependsOn("assembleRcComposePlayerReleaseXCFramework")
    from(layout.buildDirectory.dir("XCFrameworks/release"))
    archiveFileName.set("RcComposePlayer.xcframework.zip")
    destinationDirectory.set(layout.buildDirectory.dir("distributions"))
    isPreserveFileTimestamps = false
    isReproducibleFileOrder = true
  }

tasks.register("rcPlayerXcframeworkChecksum") {
  description = "Write the SPM binary-target checksum for the packaged XCFramework."
  group = "distribution"
  val zip = rcPlayerXcframeworkZip.flatMap { it.archiveFile }
  val checksumFile =
    layout.buildDirectory.file("distributions/RcComposePlayer.xcframework.zip.sha256")
  inputs.file(zip)
  outputs.file(checksumFile)
  doLast {
    // Standard check-file format, matching the other published checksum sidecars. The release
    // workflow extracts the first field for Package.swift's binaryTarget(checksum:) value.
    val digest = MessageDigest.getInstance("SHA-256")
    val hex =
      digest.digest(zip.get().asFile.readBytes()).joinToString("") { byte -> "%02x".format(byte) }
    checksumFile.get().asFile.writeText("$hex  ${zip.get().asFile.name}\n")
    logger.lifecycle("RcComposePlayer.xcframework.zip sha256: $hex")
  }
}

// A second, explicitly downloadable artifact for the experimental native UIKit player. The normal
// SwiftPM product remains source-based on the bare release tag; this archive is deliberately
// self-contained so an evaluator can extract it, add it as a local package, and resolve the Swift
// target without a second network fetch. The archive contains source only: its decoder, retained
// runtime, and UIKit renderer have no dependency on the CMP XCFramework published beside it.
val rcNativePlayerUIKitProfileTemplate = rootProject.file("distribution/native-uikit/profile.json")
val rcNativePlayerUIKitProfileFile =
  layout.buildDirectory.file("distributions/RcNativePlayerUIKit.profile.json")
val rcNativePlayerUIKitProfileVersion =
  providers.environmentVariable("PLUGIN_VERSION").orElse(project.version.toString()).get()
val rcNativePlayerUIKitSourceRevision =
  providers
    .environmentVariable("RC_NATIVE_UIKIT_SOURCE_REVISION")
    .orElse(providers.environmentVariable("GITHUB_SHA"))
    .orElse("local")
    .get()
val rcNativePlayerUIKitProfile =
  tasks.register("rcNativePlayerUIKitProfile") {
    description = "Materialize the release-versioned native UIKit support profile."
    group = "distribution"
    inputs.file(rcNativePlayerUIKitProfileTemplate)
    inputs.property("releaseVersion", rcNativePlayerUIKitProfileVersion)
    inputs.property("sourceRevision", rcNativePlayerUIKitSourceRevision)
    outputs.file(rcNativePlayerUIKitProfileFile)
    doLast {
      val output = outputs.files.singleFile
      output.parentFile.mkdirs()
      output.writeText(
        inputs.files.singleFile
          .readText()
          .replace("@VERSION@", inputs.properties.getValue("releaseVersion").toString())
          .replace("@SOURCE_REVISION@", inputs.properties.getValue("sourceRevision").toString()),
      )
    }
  }

val rcNativePlayerUIKitProfileChecksum =
  tasks.register("rcNativePlayerUIKitProfileChecksum") {
    description = "Write the checksum for the release-versioned native UIKit support profile."
    group = "distribution"
    dependsOn(rcNativePlayerUIKitProfile)
    val profile = rcNativePlayerUIKitProfileFile
    val checksumFile =
      layout.buildDirectory.file("distributions/RcNativePlayerUIKit.profile.json.sha256")
    inputs.file(profile)
    outputs.file(checksumFile)
    doLast {
      val digest = MessageDigest.getInstance("SHA-256")
      val hex =
        digest.digest(profile.get().asFile.readBytes()).joinToString("") { byte ->
          "%02x".format(byte)
        }
      checksumFile.get().asFile.writeText("$hex  ${profile.get().asFile.name}\n")
      logger.lifecycle("RcNativePlayerUIKit.profile.json sha256: $hex")
    }
  }

val rcNativePlayerUIKitPackageZip =
  tasks.register<Zip>("rcNativePlayerUIKitPackageZip") {
    description = "Package the pure-Swift native UIKit player as a local Swift package."
    group = "distribution"
    dependsOn(rcNativePlayerUIKitProfile)
    archiveFileName.set("RcNativePlayerUIKit.swiftpackage.zip")
    destinationDirectory.set(layout.buildDirectory.dir("distributions"))
    isPreserveFileTimestamps = false
    isReproducibleFileOrder = true

    into("RcNativePlayerUIKit") {
      from(rootProject.file("distribution/native-uikit/Package.swift"))
      from(rootProject.file("distribution/native-uikit/README.md"))
      from(rootProject.file("LICENSE"))
      from(rcNativePlayerUIKitProfileFile) {
        rename("RcNativePlayerUIKit.profile.json", "PROFILE.json")
      }
      into("Sources/RcPlayerAppleFonts") { from(rootProject.file("Sources/RcPlayerAppleFonts")) }
      into("Sources/RcNumerics") { from(rootProject.file("Sources/RcNumerics")) }
      into("Sources/RcNativePlayerCore") { from(rootProject.file("Sources/RcNativePlayerCore")) }
      into("Sources/RcNativePlayerUIKit") { from(rootProject.file("Sources/RcNativePlayerUIKit")) }
      // The manifest declares the test target, so its sources and fixtures ship with it: SwiftPM
      // refuses a root package whose declared target directory is missing.
      into("Tests/RcNativePlayerCoreTests") {
        from(rootProject.file("Tests/RcNativePlayerCoreTests"))
      }
      into("Tests/RcNativePlayerUIKitTests") {
        from(rootProject.file("Tests/RcNativePlayerUIKitTests"))
      }
    }
  }

tasks.register("rcNativePlayerUIKitPackageChecksum") {
  description = "Write the checksum for the downloadable native UIKit Swift package."
  group = "distribution"
  dependsOn(rcNativePlayerUIKitProfileChecksum)
  val zip = rcNativePlayerUIKitPackageZip.flatMap { it.archiveFile }
  val checksumFile =
    layout.buildDirectory.file("distributions/RcNativePlayerUIKit.swiftpackage.zip.sha256")
  inputs.file(zip)
  outputs.file(checksumFile)
  doLast {
    val digest = MessageDigest.getInstance("SHA-256")
    val hex =
      digest.digest(zip.get().asFile.readBytes()).joinToString("") { byte -> "%02x".format(byte) }
    checksumFile.get().asFile.writeText("$hex  ${zip.get().asFile.name}\n")
    logger.lifecycle("RcNativePlayerUIKit.swiftpackage.zip sha256: $hex")
  }
}

// Ships the players' baseline profile in the AAR, filtered to this module's package from the one
// corpus collection; see rc-player/baselineprofile/README.md.
baselineProfile {
  filter { include("ee.schimke.composeai.rcplayer.compose.**") }
  automaticGenerationDuringBuild = false
  saveInSrc = true
}

dependencies { baselineProfile(project(":rc-player-baselineprofile")) }
