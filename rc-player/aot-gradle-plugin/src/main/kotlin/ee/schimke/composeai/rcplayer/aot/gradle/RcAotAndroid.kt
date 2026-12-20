package ee.schimke.composeai.rcplayer.aot.gradle

import com.android.build.api.variant.AndroidComponentsExtension
import org.gradle.api.Project
import org.gradle.api.tasks.TaskProvider

/**
 * The Android half of [RcAotPlugin], in a class of its own so a build without the Android Gradle
 * plugin never loads AGP's types.
 *
 * Each set gets a task per variant, `generate<Set><Variant>RcAot`, added with
 * `addGeneratedSourceDirectory`: AGP chooses that task's output directory per variant, so one task
 * shared between variants would end with only the last variant's directory.
 */
internal object RcAotAndroid {
  fun wire(
    project: Project,
    extension: RcAotExtension,
    kotlinWired: () -> Boolean,
    register: (RcAotDocumentSet, String) -> TaskProvider<RcAotGenerateTask>,
  ) {
    val components = project.extensions.getByType(AndroidComponentsExtension::class.java)
    components.onVariants(components.selector().all()) { variant ->
      if (kotlinWired()) return@onVariants
      val kotlin = variant.sources.kotlin ?: return@onVariants
      for (set in extension.documentSets) {
        val task =
          register(
            set,
            "generate${set.name.capitalized()}${variant.name.capitalized()}RcAot",
          )
        kotlin.addGeneratedSourceDirectory(task, RcAotGenerateTask::outputDirectory)
      }
    }
    project.afterEvaluate {
      if (kotlinWired()) return@afterEvaluate
      val playsWithPlayer =
        extension.documentSets.any { it.mode.get() == RcAotDocumentSet.MODE_PLAYER }
      if (playsWithPlayer && extension.addPlayerDependency.get()) {
        project.dependencies.add(
          "api",
          "ee.schimke.composeai:rc-player-compose:${extension.playerVersion.get()}",
        )
      }
    }
  }

  private fun String.capitalized(): String = replaceFirstChar(Char::uppercaseChar)
}
