// `:rc-creation-compose-ui`: Compose UI's side of the creation fork. The conversions AndroidX's
// `remote-creation-compose` has in its `androidMain` (`Color`, `Dp`, `TextUnit`, `TextStyle`,
// `ImageBitmap`, `ImageVector`, … to their remote types), for every target Compose UI has, and what
// a capture needs to run content that uses Compose UI. In `:rc-creation-compose`'s packages, as
// upstream's are. `:rc-creation-compose` itself has no Compose UI. See ../PROVENANCE.md.
plugins {
    id("composeai.base-conventions")
    id("composeai.jvm-conventions")
    id("org.jetbrains.kotlin.multiplatform")
    id("com.android.kotlin.multiplatform.library")
    id("composeai.maven-publishing")
    alias(libs.plugins.compose.multiplatform)
    id("org.jetbrains.kotlin.plugin.compose")
}

kotlin {
    explicitApi()
    @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()
    jvm()
    iosArm64()
    iosSimulatorArm64()
    macosArm64()

    @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

    android {
        namespace = "ee.schimke.composeai.rccreation.compose.ui"
        compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
        minSdk = libs.versions.rc.player.minSdk.get().toInt()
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
        // Files with an AndroidX counterpart sit under `upstream/`, each at its upstream path, as
        // in
        // `:rc-creation-compose`; `src/` holds what the fork adds.
        commonMain {
            kotlin.srcDir("upstream/remote-creation-compose/src/androidMain/kotlin")
        }
        commonMain.dependencies {
            api(project(":rc-creation-compose"))
            @Suppress("DEPRECATION") api(compose.ui)
            @Suppress("DEPRECATION") implementation(compose.uiUtil)
        }
        commonTest.dependencies { implementation(kotlin("test")) }
    }
}

// AndroidX formats with ktfmt's kotlinlang style (4-space), and most of these sources are a copy of
// theirs; formatting them in Google style would turn every upstream refresh into a full rewrite.
// The same choice `third_party/rc-embedded-player` makes.
ktfmt { kotlinLangStyle() }

// Every published variant offers its own module's capability, and none of AndroidX's.
apply(from = "../published-capabilities.gradle.kts")

// The ABI gate, as the player modules have it: a change to the published surface shows up as a
// diff to `api/` in review. Regenerate with `./gradlew updateKotlinAbi`.
tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
    coordinates(
        artifactId = "rc-creation-compose-ui",
        displayName = "Remote Compose Creation — Compose UI conversions (Compose Multiplatform)",
        description =
            "Compose UI for rc-creation-compose: AndroidX's conversions from Color, Dp, TextStyle, ImageBitmap, ImageVector and the rest to their remote types, and captures of content that uses Compose UI, on every target Compose UI has.",
    )
}
