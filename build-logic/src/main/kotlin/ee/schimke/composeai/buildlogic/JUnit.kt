// test-only: begin
package ee.schimke.composeai.buildlogic

import org.gradle.api.Project
import org.gradle.api.artifacts.VersionCatalogsExtension
import org.gradle.api.tasks.testing.Test
import org.gradle.kotlin.dsl.getByType
import org.gradle.kotlin.dsl.withType

private val testConfigurations =
  setOf("testImplementation", "jvmTestImplementation", "androidHostTestImplementation")

private val testRuntimeConfigurations =
  setOf("testRuntimeOnly", "jvmTestRuntimeOnly", "androidHostTestRuntimeOnly")

/**
 * JUnit 6 for every test task, KMP's `jvmTest` and the Android host tests included. The BOM lifts
 * the JUnit 5 that `kotlin("test")` asks for. A module whose tests need JUnit 4 rules adds the
 * vintage engine, which runs its `org.junit.Test` classes beside the Jupiter ones; one that runs on
 * JUnit 4 alone calls `useJUnit()` on its own task, which wins over this.
 */
internal fun Project.configureJUnit() {
  // Not compose-preview's own render tasks (`composePreviewRender`, ...), which are JUnit 4.
  tasks.withType<Test>().configureEach {
    if (!name.startsWith("composePreview")) useJUnitPlatform()
  }
  val libs = extensions.getByType<VersionCatalogsExtension>().named("libs")
  configurations.configureEach {
    if (name in testConfigurations) {
      project.dependencies.add(
        name,
        project.dependencies.platform(libs.findLibrary("junit-bom").get()),
      )
    }
    if (name in testRuntimeConfigurations) {
      project.dependencies.add(name, libs.findLibrary("junit-jupiter-engine").get())
      project.dependencies.add(name, libs.findLibrary("junit-platform-launcher").get())
    }
  }
}
// test-only: end
