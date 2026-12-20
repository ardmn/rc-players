package ee.schimke.composeai.buildlogic

import org.gradle.api.file.DirectoryProperty
import org.gradle.api.tasks.JavaExec
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.Sync

/**
 * Runs `RcAotMain` into [outputDirectory], for a build in this repository that compiles `.rc`
 * documents ahead of time without the published Gradle plugin (which it cannot apply to itself).
 * AGP takes [outputDirectory] as a generated source directory.
 */
abstract class RcAotSourcesTask : JavaExec() {
  @get:OutputDirectory abstract val outputDirectory: DirectoryProperty
}

/** Copies documents into [outputDirectory], which AGP takes as generated assets. */
abstract class RcAotAssetsTask : Sync() {
  @get:OutputDirectory abstract val outputDirectory: DirectoryProperty
}
