package ee.schimke.composeai.rcplayer.aot.gradle

import java.io.ByteArrayOutputStream
import javax.inject.Inject
import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.CacheableTask
import org.gradle.api.tasks.Classpath
import org.gradle.api.tasks.IgnoreEmptyDirectories
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.process.ExecOperations

/**
 * Compiles one document set with `RcAotMain`, in a separate JVM on the `rcAotCompiler` classpath.
 *
 * Out of process on purpose: the compiler links the player stack and its own Kotlin standard
 * library, neither of which belongs on Gradle's classpath next to whatever Kotlin Gradle plugin the
 * build applies.
 */
@CacheableTask
public abstract class RcAotGenerateTask : DefaultTask() {
  /** The `.rc` files. Only their names and bytes matter: the name becomes the function's name. */
  @get:InputFiles
  @get:IgnoreEmptyDirectories
  @get:PathSensitive(PathSensitivity.NAME_ONLY)
  public abstract val documents: ConfigurableFileCollection

  @get:Classpath public abstract val compilerClasspath: ConfigurableFileCollection

  @get:Input public abstract val packageName: Property<String>

  /** `player` or `compose`. */
  @get:Input public abstract val mode: Property<String>

  /** `public` or `internal`. */
  @get:Input public abstract val visibility: Property<String>

  @get:OutputDirectory public abstract val outputDirectory: DirectoryProperty

  @get:Inject protected abstract val execOperations: ExecOperations

  @TaskAction
  public fun generate() {
    // The compiler names each player after its file, so `light/card.rc` and `dark/card.rc` would
    // write one file and the second would silently replace the first.
    val duplicates = documents.files.groupBy { it.name }.filterValues { it.size > 1 }
    if (duplicates.isNotEmpty()) {
      throw GradleException(
        "$path: documents in one set need different file names, since the file name is the " +
          "player's name. " +
          duplicates.values.joinToString("; ") { files ->
            files.map { it.path }.sorted().joinToString(" and ")
          },
      )
    }
    val out = outputDirectory.get().asFile
    out.deleteRecursively()
    out.mkdirs()
    val compilerMode =
      when (val mode = mode.get()) {
        RcAotDocumentSet.MODE_PLAYER -> "bytes"
        RcAotDocumentSet.MODE_COMPOSE -> "direct"
        else ->
          throw GradleException("$path: mode must be \"player\" or \"compose\", not \"$mode\"")
      }
    val errors = ByteArrayOutputStream()
    val result = execOperations.javaexec { spec ->
      spec.classpath = compilerClasspath
      spec.mainClass.set(MAIN_CLASS)
      spec.args(
        listOf(
          "--package=${packageName.get()}",
          "--out=${out.absolutePath}",
          "--mode=$compilerMode",
          "--visibility=${visibility.get()}",
          "--strict=true",
        ) + documents.files.map { it.absolutePath }.sorted(),
      )
      spec.errorOutput = errors
      spec.isIgnoreExitValue = true
    }
    val stderr = errors.toString(Charsets.UTF_8.name()).trim()
    if (result.exitValue != 0) {
      throw GradleException(stderr.ifEmpty { "$MAIN_CLASS exited with ${result.exitValue}" })
    }
    if (stderr.isNotEmpty()) logger.warn(stderr)
  }

  private companion object {
    const val MAIN_CLASS = "ee.schimke.composeai.rcplayer.aot.RcAotMain"
  }
}
