package ee.schimke.composeai.rcplayer.aot.gradle

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.disable
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream
import kotlin.io.path.createTempDirectory
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.gradle.testkit.runner.GradleRunner
import org.gradle.testkit.runner.TaskOutcome

/**
 * The plugin as a user meets it: resolved by id and version from a repository, applied to a library
 * that publishes, and the library consumed by a build that has never heard of the plugin.
 *
 * Everything comes by coordinates from the root build's `local-build-repo`, which the
 * `functionalTest` task fills first: the plugin and its marker, the compiler, and the player stack.
 */
val RcAotPluginFunctionalTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    testFixture { TemporaryFolder() } closeWith
      {
        root.deleteRecursively()
      } asContextForEach
      {
        test("a library publishes both modes and a consumer renders them") {
          val repository = newFolder("repository")
          val library = newFolder("library")
          writeLibrary(library, repository, compose = BUTTON)

          val published = gradle(library, "publish").build()
          assertEquals(TaskOutcome.SUCCESS, published.task(":generateCardsRcAot")?.outcome)
          assertEquals(TaskOutcome.SUCCESS, published.task(":generateBadgeRcAot")?.outcome)
          val pom = repository.resolve("com/example/rc-library/1.0/rc-library-1.0.pom").readText()
          // The player set's dependency, published as `api` so a consumer compiles against its
          // types.
          // A JVM library's POM names the KMP module's JVM artifact.
          assertContains(pom, "<artifactId>rc-player-compose-jvm</artifactId>")

          val consumer = newFolder("consumer")
          writeConsumer(consumer, repository)
          gradle(consumer, "test").build()
          val results = consumer.resolve("build/test-results/test/TEST-RendersTest.xml").readText()
          assertContains(results, "tests=\"2\" skipped=\"0\" failures=\"0\" errors=\"0\"")
        }

        /**
         * An Android library under AGP 9's built-in Kotlin, which applies no Kotlin plugin: the
         * players join each variant's Kotlin sources, the release AAR carries both sets, and an
         * Android consumer compiles against the published coordinates.
         */
        test(
          "an android library publishes both modes and a consumer compiles them",
          testConfig = if (androidSdk.isEmpty()) TestConfig.disable() else TestConfig,
        ) {
          val repository = newFolder("repository")
          val library = newFolder("android-library")
          library.resolve("settings.gradle.kts").writeText(settings("rc-android-library"))
          library.resolve("local.properties").writeText(sdkDir())
          library
            .resolve("build.gradle.kts")
            .writeText(
              """
        plugins {
          id("com.android.library") version "$agpVersion"
          id("org.jetbrains.kotlin.plugin.compose") version "$kotlinVersion"
          id("ee.schimke.composeai.rc-player-aot") version "$pluginVersion"
          `maven-publish`
        }

        group = "com.example"
        version = "1.0"

        android {
          namespace = "com.example.rc"
          compileSdk = $androidCompileSdk
          defaultConfig { minSdk = 24 }
          publishing { singleVariant("release") }
        }

        kotlin { explicitApi() }

        dependencies {
          api("androidx.compose.foundation:foundation:$androidxComposeVersion")
        }

        rcAot {
          documentSets {
            register("cards") { packageName = "com.example.cards" }
            register("badge") {
              packageName = "com.example.badge"
              compose()
            }
          }
        }

        publishing {
          publications {
            register<MavenPublication>("release") { afterEvaluate { from(components["release"]) } }
          }
          repositories { maven { url = uri("${repository.invariantSeparatorsPath}") } }
        }
        """
                .trimIndent(),
            )
          copyDocument(APPCARD, library.resolve("src/rc/cards"))
          copyDocument(BUTTON, library.resolve("src/rc/badge"))

          val published = gradle(library, "publish").build()
          assertEquals(TaskOutcome.SUCCESS, published.task(":generateCardsReleaseRcAot")?.outcome)
          assertEquals(TaskOutcome.SUCCESS, published.task(":generateBadgeReleaseRcAot")?.outcome)

          val coordinates = repository.resolve("com/example/rc-android-library/1.0")
          assertContains(
            coordinates.resolve("rc-android-library-1.0.pom").readText(),
            "<artifactId>rc-player-compose</artifactId>",
          )
          val classes = aarClasses(coordinates.resolve("rc-android-library-1.0.aar"))
          assertContains(classes, "com/example/cards/AppcardIdealDefaultCompactRcDocument.class")
          // The compose set's file is `…RcDirect.kt`; match the player's file class either way.
          assertTrue(
            classes.any { it.startsWith("com/example/cards/AppcardIdealDefaultCompactRc") },
          )
          assertTrue(
            classes.any { it.startsWith("com/example/badge/ButtonFilledIdealDefaultCompactRc") },
            "the compose set is missing from the AAR: $classes",
          )

          val consumer = newFolder("android-consumer")
          consumer
            .resolve("settings.gradle.kts")
            .writeText(settings("rc-android-consumer", repository))
          consumer.resolve("local.properties").writeText(sdkDir())
          consumer
            .resolve("build.gradle.kts")
            .writeText(
              """
        plugins {
          id("com.android.library") version "$agpVersion"
          id("org.jetbrains.kotlin.plugin.compose") version "$kotlinVersion"
        }

        android {
          namespace = "com.example.consumer"
          compileSdk = $androidCompileSdk
          defaultConfig { minSdk = 24 }
        }

        dependencies { implementation("com.example:rc-android-library:1.0") }
        """
                .trimIndent(),
            )
          val source = consumer.resolve("src/main/kotlin/com/example/consumer/Both.kt")
          source.parentFile.mkdirs()
          source.writeText(
            """
            package com.example.consumer

            import androidx.compose.runtime.Composable
            import androidx.compose.ui.Modifier
            import com.example.badge.ButtonFilledIdealDefaultCompactRc
            import com.example.cards.AppcardIdealDefaultCompactRc

            @Composable
            fun Both() {
              AppcardIdealDefaultCompactRc(Modifier)
              ButtonFilledIdealDefaultCompactRc(Modifier)
            }
            """
              .trimIndent(),
          )
          val compiled = gradle(consumer, "compileReleaseKotlin").build()
          assertEquals(TaskOutcome.SUCCESS, compiled.task(":compileReleaseKotlin")?.outcome)
        }

        test("a document compose mode cannot compile fails the build by name") {
          val library = newFolder("library")
          writeLibrary(library, newFolder("repository"), compose = APPCARD)

          val failed = gradle(library, "compileKotlin").buildAndFail()
          assertContains(failed.output, "$APPCARD: layout Image")
          assertContains(failed.output, "mode = \"player\"")
        }

        test("two documents with one name fail the build") {
          val library = newFolder("library")
          writeLibrary(library, newFolder("repository"), compose = BUTTON)
          copyDocument(APPCARD, library.resolve("src/rc/cards/dark"))

          val failed = gradle(library, "compileKotlin").buildAndFail()
          assertContains(failed.output, "documents in one set need different file names")
          assertContains(failed.output, "dark/$APPCARD")
        }

        test("the generated players can be internal") {
          val library = newFolder("library")
          writeLibrary(library, newFolder("repository"), compose = BUTTON)
          library
            .resolve("build.gradle.kts")
            .appendText(
              """
              rcAot.documentSets.configureEach { visibility = "internal" }
              """
                .trimIndent(),
            )
          gradle(library, "compileKotlin").build()
          val generated =
            library.resolve("build/generated/rcAot/badge/com/example/badge").listFiles()!!.filter {
              it.extension == "kt"
            }
          assertTrue(generated.isNotEmpty())
          generated.forEach { file ->
            assertTrue(
              file.readLines().none { it.startsWith("public ") },
              "${file.name} still declares a public top-level",
            )
          }
        }
      }
  }

/** Plays with the player only: direct Compose refuses its `layout Image`. */
private const val APPCARD = "appcard__ideal__default__compact.rc"

/** Compiles straight to Compose. */
private const val BUTTON = "button-filled__ideal__default__compact.rc"

private val localBuildRepository = File(System.getProperty("rcAot.localBuildRepository"))

private val pluginVersion = System.getProperty("rcAot.pluginVersion")

private val kotlinVersion = System.getProperty("rcAot.kotlinVersion")

private val composeVersion = System.getProperty("rcAot.composeVersion")

private val corpus = File(System.getProperty("rcAot.corpus"))

private val agpVersion = System.getProperty("rcAot.agpVersion")

private val androidxComposeVersion = System.getProperty("rcAot.androidxComposeVersion")

private val androidCompileSdk = System.getProperty("rcAot.androidCompileSdk")

private val androidSdk = System.getProperty("rcAot.androidSdk").orEmpty()

private fun sdkDir(): String = "sdk.dir=${File(androidSdk).invariantSeparatorsPath}\n"

/** The class entries of an AAR's `classes.jar`. */
private fun aarClasses(aar: File): Set<String> =
  ZipFile(aar).use { zip ->
    val jar = zip.getInputStream(zip.getEntry("classes.jar")).readBytes()
    ZipInputStream(jar.inputStream()).use { classes ->
      generateSequence { classes.nextEntry }.map { it.name }.toSet()
    }
  }

private fun writeLibrary(dir: File, repository: File, compose: String) {
  dir.resolve("settings.gradle.kts").writeText(settings("rc-library"))
  dir
    .resolve("build.gradle.kts")
    .writeText(
      """
        plugins {
          id("org.jetbrains.kotlin.jvm") version "$kotlinVersion"
          id("org.jetbrains.kotlin.plugin.compose") version "$kotlinVersion"
          id("ee.schimke.composeai.rc-player-aot") version "$pluginVersion"
          `maven-publish`
        }

        group = "com.example"
        version = "1.0"

        // A published library under explicit API mode: the generated code has to satisfy it.
        kotlin { explicitApi() }

        dependencies {
          // `compose` sets generate plain Compose UI, so the library brings Compose itself.
          api("org.jetbrains.compose.foundation:foundation:$composeVersion")
        }

        rcAot {
          documentSets {
            register("cards") { packageName = "com.example.cards" }
            register("badge") {
              packageName = "com.example.badge"
              compose()
            }
          }
        }

        publishing {
          publications { create<MavenPublication>("maven") { from(components["java"]) } }
          repositories { maven { url = uri("${repository.invariantSeparatorsPath}") } }
        }

        """
        .trimIndent(),
    )
  copyDocument(APPCARD, dir.resolve("src/rc/cards"))
  copyDocument(compose, dir.resolve("src/rc/badge"))
}

private fun writeConsumer(dir: File, repository: File) {
  dir.resolve("settings.gradle.kts").writeText(settings("rc-consumer", repository))
  dir
    .resolve("build.gradle.kts")
    .writeText(
      """
        plugins {
          id("org.jetbrains.kotlin.jvm") version "$kotlinVersion"
          id("org.jetbrains.kotlin.plugin.compose") version "$kotlinVersion"
          id("org.jetbrains.compose") version "$composeVersion"
        }

        dependencies {
          implementation("com.example:rc-library:1.0")
          @Suppress("DEPRECATION") testImplementation(compose.desktop.currentOs)
          testImplementation(kotlin("test"))
        }

        tasks.test { useJUnit() }
        """
        .trimIndent(),
    )
  val test = dir.resolve("src/test/kotlin/RendersTest.kt")
  test.parentFile.mkdirs()
  test.writeText(
    """
    import androidx.compose.ui.ImageComposeScene
    import androidx.compose.ui.Modifier
    import androidx.compose.ui.unit.Density
    import com.example.badge.ButtonFilledIdealDefaultCompactRc
    import com.example.cards.AppcardIdealDefaultCompactRc
    import com.example.cards.AppcardIdealDefaultCompactRcDocument
    import kotlin.test.Test
    import kotlin.test.assertTrue
    import org.jetbrains.skia.Bitmap

    class RendersTest {
      private fun inked(content: @androidx.compose.runtime.Composable () -> Unit): Int {
        val scene = ImageComposeScene(400, 400, Density(1f), content = content)
        try {
          val bitmap = Bitmap.makeFromImage(scene.render())
          var inked = 0
          for (y in 0 until bitmap.height) for (x in 0 until bitmap.width) {
            if ((bitmap.getColor(x, y) ushr 24) != 0) inked++
          }
          return inked
        } finally {
          scene.close()
        }
      }

      @Test fun thePlayerModeComponentRenders() {
        assertTrue(AppcardIdealDefaultCompactRcDocument.WIDTH > 0)
        assertTrue(inked { AppcardIdealDefaultCompactRc(Modifier) } > 0)
      }

      @Test fun theComposeModeComponentRenders() {
        assertTrue(inked { ButtonFilledIdealDefaultCompactRc(Modifier) } > 0)
      }
    }
    """
      .trimIndent(),
  )
}

private fun settings(name: String, vararg repositories: File): String {
  val extra =
    repositories.joinToString("") {
      "    maven { url = uri(\"${it.invariantSeparatorsPath}\") }\n"
    }
  val local = "maven { url = uri(\"${localBuildRepository.invariantSeparatorsPath}\") }"
  return """
      pluginManagement {
        repositories {
          $local
          gradlePluginPortal()
          mavenCentral()
          google()
        }
      }

      dependencyResolutionManagement {
        repositories {
      $extra    $local
          mavenCentral()
          google()
        }
      }

      rootProject.name = "$name"
      """
    .trimIndent()
}

private fun copyDocument(name: String, to: File) {
  to.mkdirs()
  corpus.resolve(name).copyTo(to.resolve(name))
}

private val gradleUserHome = File(System.getProperty("rcAot.gradleUserHome"))

/**
 * A build in [dir], in the Gradle home of the build that runs this test. TestKit's own home starts
 * empty: every CI run would download Kotlin, Compose and AGP again, and without the init script
 * that CI installs to reach them through its Maven mirror, so Maven Central refuses some (429).
 */
private fun gradle(dir: File, vararg arguments: String): GradleRunner =
  GradleRunner.create()
    .withTestKitDir(gradleUserHome)
    .withProjectDir(dir)
    .withArguments(*arguments, "--stacktrace")
    .forwardOutput()

/** A directory of its own for each test. */
private class TemporaryFolder {
  val root: File = createTempDirectory("rc-aot").toFile()

  fun newFolder(name: String): File = root.resolve(name).apply { mkdirs() }
}
