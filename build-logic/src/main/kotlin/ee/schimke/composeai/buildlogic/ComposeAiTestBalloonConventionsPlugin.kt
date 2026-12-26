// test-only: begin
package ee.schimke.composeai.buildlogic

import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.artifacts.VersionCatalogsExtension
import org.gradle.kotlin.dsl.getByType

// Device tests are here because the compiler plugin runs on them too, and stops the build if it can't
// find the framework.
private val frameworkConfigurations =
  setOf("testImplementation", "commonTestImplementation", "androidDeviceTestImplementation")

/**
 * TestBalloon for a module's own tests, on every target it has, beside any JUnit classes.
 *
 * On the JVM it is a JUnit Platform engine. Android's host tests run it through JUnit 4 instead, so
 * they need the vintage engine: without it the suites are skipped and the build stays green.
 */
class ComposeAiTestBalloonConventionsPlugin : Plugin<Project> {
  override fun apply(project: Project) {
    project.pluginManager.apply("de.infix.testBalloon")
    val libs = project.extensions.getByType<VersionCatalogsExtension>().named("libs")
    fun add(configuration: String, library: String) {
      project.dependencies.add(configuration, libs.findLibrary(library).get())
    }
    project.configurations.configureEach {
      when (name) {
        in frameworkConfigurations -> add(name, "testballoon-framework-core")
        "androidHostTestImplementation" -> add(name, "junit")
        "androidHostTestRuntimeOnly" -> add(name, "junit-vintage-engine")
      }
    }
  }
}
// test-only: end
