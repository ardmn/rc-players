import org.jetbrains.kotlin.gradle.dsl.KotlinVersion

plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  `java-gradle-plugin`
  id("composeai.maven-publishing")
}

// `:rc-player-aot-gradle-plugin` — `ee.schimke.composeai.rc-player-aot`, the Gradle plugin that
// compiles a project's `.rc` documents with `:rc-player-aot` and adds the players to its Kotlin
// sources. A library applies it and publishes the players like any other API; its consumers need
// neither the plugin nor the documents. See docs/design/RC_AOT_PLAYER.md.

// The versions the plugin defaults to: the compiler it runs and the player a `player` set depends
// on, as this build publishes them. Read off the projects rather than repeated here, so a release
// that publishes only some modules still names versions that exist — and so the publish plan,
// which follows every `project(":…")` a build file names, republishes the plugin when either moves.
evaluationDependsOn(":rc-player-aot")

evaluationDependsOn(":rc-player-compose")

val releasedVersions =
  mapOf(
    "rc-player-aot" to project(":rc-player-aot").version.toString(),
    "rc-player-compose" to project(":rc-player-compose").version.toString(),
  )

val writeReleasedVersions =
  tasks.register("writeReleasedVersions") {
    val out = layout.buildDirectory.dir("generated/rcAotVersions")
    val text = releasedVersions.entries.joinToString("") { "${it.key}=${it.value}\n" }
    inputs.property("versions", text)
    outputs.dir(out)
    doLast {
      val file =
        out.get().file("ee/schimke/composeai/rcplayer/aot/gradle/versions.properties").asFile
      file.parentFile.mkdirs()
      file.writeText(text)
    }
  }

sourceSets.named("main") { resources.srcDir(writeReleasedVersions) }

kotlin {
  explicitApi()
  // Gradle loads the plugin next to its own Kotlin runtime and compiles build scripts against its
  // classes with its embedded compiler, so it is built for the Kotlin that Gradle 9.0 embeds
  // rather than the one this repository compiles with.
  target.compilations.named("main") {
    compileTaskProvider.configure {
      compilerOptions {
        apiVersion.set(KotlinVersion.KOTLIN_2_2)
        languageVersion.set(KotlinVersion.KOTLIN_2_2)
        freeCompilerArgs.add("-Xsuppress-version-warnings")
      }
    }
  }
}

val functionalTest: SourceSet = sourceSets.create("functionalTest")

dependencies {
  compileOnly("org.jetbrains.kotlin:kotlin-gradle-plugin:${libs.versions.kotlin.get()}")
  compileOnly("com.android.tools.build:gradle-api:${libs.versions.agp.get()}")

  "functionalTestImplementation"(libs.testballoon.framework.core)
  "functionalTestImplementation"(kotlin("test"))
  "functionalTestImplementation"(gradleTestKit())
  // The conventions add it to the test source sets that Gradle and Kotlin make themselves.
  "functionalTestRuntimeOnly"(platform(libs.junit.bom))
  "functionalTestRuntimeOnly"(libs.junit.platform.launcher)
}

gradlePlugin {
  plugins {
    register("rcPlayerAot") {
      id = "ee.schimke.composeai.rc-player-aot"
      implementationClass = "ee.schimke.composeai.rcplayer.aot.gradle.RcAotPlugin"
      displayName = "Remote Compose ahead-of-time documents"
      description =
        "Compiles .rc documents to Kotlin at build time, as players over rc-player-compose or as plain Compose UI."
    }
  }
}

// The functional test is a user's build: a library applies the plugin from the plugin-under-test
// classpath, resolves the compiler and the player by coordinates, publishes, and a consumer
// compiles
// against what it published. So the modules those coordinates name are published first, to the
// root build's `local-build-repo`, JVM publications only.
val localBuildRepository = rootProject.layout.buildDirectory.dir("local-build-repo")

val publishedForFunctionalTest =
  listOf(
    ":rc-player-trace",
    ":rc-player-protocol",
    ":rc-player-runtime",
    ":rc-player-edit-stream",
    ":rc-player-edit",
    ":rc-player-compose",
  )

val androidSdk =
  providers
    .environmentVariable("ANDROID_HOME")
    .orElse(
      providers
        .fileContents(rootProject.layout.projectDirectory.file("local.properties"))
        .asText
        .map { text ->
          text
            .lines()
            .firstOrNull { it.startsWith("sdk.dir=") }
            ?.substringAfter("=")
            ?.trim()
            .orEmpty()
        },
    )

val functionalTestTask =
  tasks.register<Test>("functionalTest") {
    description = "Applies the plugin to a library, publishes it, and compiles a consumer."
    group = "verification"
    testClassesDirs = functionalTest.output.classesDirs
    classpath = functionalTest.runtimeClasspath
    useJUnitPlatform()
    // The Android publications build the stack's AARs, which needs the SDK the Android case is
    // skipped without; on a host with none the JVM cases still run.
    val hasAndroidSdk = androidSdk.orElse("").get().isNotEmpty()
    publishedForFunctionalTest.forEach { path ->
      dependsOn("$path:publishKotlinMultiplatformPublicationToLocalBuildRepository")
      dependsOn("$path:publishJvmPublicationToLocalBuildRepository")
      if (hasAndroidSdk) dependsOn("$path:publishAndroidPublicationToLocalBuildRepository")
    }
    dependsOn(":rc-player-aot:publishMavenPublicationToLocalBuildRepository")
    dependsOn("publishAllPublicationsToLocalBuildRepository")
    systemProperty("rcAot.pluginVersion", project.version.toString())
    systemProperty(
      "rcAot.corpus",
      rootProject.file("scripts/rc-catalog-corpus/corpus").absolutePath,
    )
    systemProperty("rcAot.localBuildRepository", localBuildRepository.get().asFile.absolutePath)
    systemProperty("rcAot.kotlinVersion", libs.versions.kotlin.get())
    systemProperty("rcAot.composeVersion", libs.versions.compose.multiplatform.get())
    systemProperty("rcAot.agpVersion", libs.versions.agp.get())
    systemProperty(
      "rcAot.androidxComposeVersion",
      libs.versions.androidx.compose.asProvider().get(),
    )
    systemProperty("rcAot.androidCompileSdk", libs.versions.rc.player.compileSdk.get())
    // The SDK this build itself uses, handed to the nested Android builds as `sdk.dir`: from
    // ANDROID_HOME as on CI, else the root `local.properties` a developer checkout carries. Empty
    // when there is neither, and the Android case is skipped.
    systemProperty("rcAot.androidSdk", androidSdk.orElse("").get())
    // The Gradle home the test builds share with this one, for its downloads and its init scripts.
    systemProperty("rcAot.gradleUserHome", gradle.gradleUserHomeDir.absolutePath)
    // The test builds resolve Kotlin, Compose and the Gradle plugins they apply from the network
    // and run a Gradle build each; neither belongs in the up-to-date check.
    outputs.upToDateWhen { false }
  }

tasks.named("check") { dependsOn(functionalTestTask) }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-aot-gradle-plugin",
    displayName = "Remote Compose Player — Ahead-of-Time Gradle Plugin",
    description =
      "The ee.schimke.composeai.rc-player-aot Gradle plugin: compiles a project's .rc documents with rc-player-aot and adds the generated players to its Kotlin sources, so a library can publish them.",
  )
}
