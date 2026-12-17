package ee.schimke.composeai.rcplayer.aot.gradle

import java.io.File
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.gradle.testkit.runner.GradleRunner
import org.gradle.testkit.runner.TaskOutcome
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * The plugin as a user meets it: resolved by id and version from a repository, applied to a library
 * that publishes, and the library consumed by a build that has never heard of the plugin.
 *
 * Everything comes by coordinates from the root build's `local-build-repo`, which the
 * `functionalTest` task fills first: the plugin and its marker, the compiler, and the player stack.
 */
class RcAotPluginFunctionalTest {
  @get:Rule val temporaryFolder = TemporaryFolder()

  private val localBuildRepository = File(System.getProperty("rcAot.localBuildRepository"))
  private val pluginVersion = System.getProperty("rcAot.pluginVersion")
  private val kotlinVersion = System.getProperty("rcAot.kotlinVersion")
  private val composeVersion = System.getProperty("rcAot.composeVersion")
  private val corpus = File(System.getProperty("rcAot.corpus"))

  @Test
  fun aLibraryPublishesBothModesAndAConsumerRendersThem() {
    val repository = temporaryFolder.newFolder("repository")
    val library = temporaryFolder.newFolder("library")
    writeLibrary(library, repository, compose = BUTTON)

    val published = gradle(library, "publish").build()
    assertEquals(TaskOutcome.SUCCESS, published.task(":generateCardsRcAot")?.outcome)
    assertEquals(TaskOutcome.SUCCESS, published.task(":generateBadgeRcAot")?.outcome)
    val pom = repository.resolve("com/example/rc-library/1.0/rc-library-1.0.pom").readText()
    // The player set's dependency, published as `api` so a consumer compiles against its types.
    // A JVM library's POM names the KMP module's JVM artifact.
    assertContains(pom, "<artifactId>rc-player-compose-jvm</artifactId>")

    val consumer = temporaryFolder.newFolder("consumer")
    writeConsumer(consumer, repository)
    gradle(consumer, "test").build()
    val results = consumer.resolve("build/test-results/test/TEST-RendersTest.xml").readText()
    assertContains(results, "tests=\"2\" skipped=\"0\" failures=\"0\" errors=\"0\"")
  }

  @Test
  fun aDocumentComposeModeCannotCompileFailsTheBuildByName() {
    val library = temporaryFolder.newFolder("library")
    writeLibrary(library, temporaryFolder.newFolder("repository"), compose = APPCARD)

    val failed = gradle(library, "compileKotlin").buildAndFail()
    assertContains(failed.output, "$APPCARD: layout Image")
    assertContains(failed.output, "mode = \"player\"")
  }

  @Test
  fun twoDocumentsWithOneNameFailTheBuild() {
    val library = temporaryFolder.newFolder("library")
    writeLibrary(library, temporaryFolder.newFolder("repository"), compose = BUTTON)
    copyDocument(APPCARD, library.resolve("src/rc/cards/dark"))

    val failed = gradle(library, "compileKotlin").buildAndFail()
    assertContains(failed.output, "documents in one set need different file names")
    assertContains(failed.output, "dark/$APPCARD")
  }

  @Test
  fun theGeneratedPlayersCanBeInternal() {
    val library = temporaryFolder.newFolder("library")
    writeLibrary(library, temporaryFolder.newFolder("repository"), compose = BUTTON)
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

  private fun gradle(dir: File, vararg arguments: String): GradleRunner =
    GradleRunner.create()
      .withProjectDir(dir)
      .withArguments(*arguments, "--stacktrace")
      .forwardOutput()

  private companion object {
    /** Plays with the player only: direct Compose refuses its `layout Image`. */
    const val APPCARD = "appcard__ideal__default__compact.rc"

    /** Compiles straight to Compose. */
    const val BUTTON = "button-filled__ideal__default__compact.rc"
  }
}
