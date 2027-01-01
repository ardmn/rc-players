import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget
import org.jetbrains.kotlin.konan.target.Family

// Unix-style command-line tools for Remote Compose documents and streams, in one native program
// (`rctools`) that runs as whichever tool it is called as. Never published to Maven. See README.md.
plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

/**
 * Writes `RcOperationJson.kt`: every operation of `:rc-player-protocol`'s model to and from JSON,
 * from the model's own constructors. Kotlin/Native has no reflection to do this with, and written
 * by hand it would be 150 operations to keep in step. A property of a type this does not know fails
 * the build, so a new operation is either converted or noticed.
 */
abstract class GenerateRcOperationJson : DefaultTask() {
  @get:InputFiles
  @get:PathSensitive(PathSensitivity.RELATIVE)
  abstract val model: ConfigurableFileCollection

  @get:OutputDirectory abstract val outputDirectory: DirectoryProperty

  private class Property(val name: String, val type: String)

  private class Model(
    val name: String,
    val isObject: Boolean,
    parameters: String,
    val supertypes: String,
  ) {
    /** Read only when the model is used: the protocol has classes that are not its model. */
    val properties: List<Property> by lazy { properties(parameters) }
  }

  @TaskAction
  fun generate() {
    val sources =
      model.files
        .sortedBy { it.name }
        .joinToString("\n") { file ->
          file
            .readText()
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("""//.*"""), "")
        }
    val sealedNames =
      Regex("""sealed interface (Rc\w+)""").findAll(sources).map { it.groupValues[1] }.toSet()
    val classes = LinkedHashMap<String, Model>()
    val valueClasses = mutableSetOf<String>()
    val enums =
      Regex("""enum class (Rc\w+)""").findAll(sources).map { it.groupValues[1] }.toMutableSet()
    val declaration =
      Regex(
        """^( *)public (data class|class|value class|data object|sealed interface) (\w+)([(:\s{]?)""",
        RegexOption.MULTILINE,
      )
    var enclosing = ""
    for (match in declaration.findAll(sources)) {
      val (indent, kind, name) = match.destructured
      if (indent.isEmpty()) enclosing = if (kind == "sealed interface") name else ""
      if (indent.isNotEmpty() && enclosing.isEmpty()) continue
      if (kind == "sealed interface") continue
      val qualified = if (indent.isEmpty()) name else "$enclosing.$name"
      var at = match.range.last
      val parameters =
        if (sources[at] == '(') {
          var depth = 0
          val open = at
          do {
            if (sources[at] == '(') depth++
            if (sources[at] == ')') depth--
            at++
          } while (depth > 0)
          sources.substring(open + 1, at - 1)
        } else ""
      if (kind == "value class") {
        valueClasses += name
        continue
      }
      val rest = sources.substring(at).trimStart()
      val supertypes =
        if (rest.startsWith(":"))
          rest.drop(1).substringBefore('{').lineSequence().take(3).joinToString(" ").trim()
        else ""
      classes[qualified] = Model(qualified, kind == "data object", parameters, supertypes)
    }

    val operations =
      classes.values.filter {
        Regex("""^RcOperation\b""").containsMatchIn(it.supertypes) && it.name != "RcHeader"
      }
    val used = LinkedHashSet<String>()
    val pending = ArrayDeque<String>()

    fun elements(type: String): String = type.substringAfter('<').substringBeforeLast('>')

    fun encode(type: String, value: String): String =
      when {
        type.endsWith("?") -> "($value?.let { v -> ${encode(type.dropLast(1), "v")} } ?: JsonNull)"
        type in setOf("Int", "Long", "Short") -> "JsonPrimitive($value)"
        type == "Boolean" -> "JsonPrimitive($value)"
        type == "String" -> "JsonPrimitive($value)"
        type == "Float" -> "floatJson($value)"
        type == "RcFloatWord" -> "wordJson($value)"
        type == "ByteArray" -> "bytesJson($value)"
        type.startsWith("List<") -> "listJson($value) { v -> ${encode(elements(type), "v")} }"
        type.startsWith("Map<") ->
          "mapJson($value) { v -> ${encode(elements(type).substringAfter(',').trim(), "v")} }"
        type in valueClasses -> "JsonPrimitive($value.wireValue)"
        type in enums -> "JsonPrimitive($value.name)"
        type in sealedNames || type in classes -> {
          if (used.add(type)) pending += type
          "write${type.replace(".", "")}($value)"
        }
        else -> throw GradleException("No JSON form for a property of type $type")
      }

    fun decode(type: String, json: String): String =
      when {
        type.endsWith("?") -> "$json.orNull()?.let { v -> ${decode(type.dropLast(1), "v")} }"
        type == "Int" -> "$json.int()"
        type == "Long" -> "$json.long()"
        type == "Short" -> "$json.int().toShort()"
        type == "Boolean" -> "$json.boolean()"
        type == "String" -> "$json.string()"
        type == "Float" -> "$json.float()"
        type == "RcFloatWord" -> "$json.word()"
        type == "ByteArray" -> "$json.bytes()"
        type.startsWith("List<") -> "$json.list { v -> ${decode(elements(type), "v")} }"
        type.startsWith("Map<") -> {
          val (key, item) = elements(type).split(",", limit = 2).map(String::trim)
          val keys = if (key == "Int") "it.toInt()" else "it"
          "$json.map({ $keys }) { v -> ${decode(item, "v")} }"
        }
        type in valueClasses -> "$type($json.int())"
        type in enums -> "enumOf<$type>($json.string())"
        else -> "read${type.replace(".", "")}($json.fields())"
      }

    // An ARGB color reads as "#ff4fc3f7"; anything else that is an Int stays a number.
    fun write(model: Model, property: Property, value: String): String =
      if (property.name == "argb" && property.type == "Int") "colorJson($value.argb)"
      else encode(property.type, "$value.${property.name}")

    fun body(model: Model, value: String, first: String?): String =
      (listOfNotNull(first) +
          model.properties
            .filter { it.name != "opcode" }
            .map { "\"${it.name}\" to ${write(model, it, value)}" })
        .joinToString(",\n      ", "jsonOf(\n      ", ",\n    )")

    fun make(model: Model, json: String): String {
      if (model.isObject) return model.name
      val arguments =
        model.properties.joinToString(", ") {
          if (it.name == "opcode") "opcode = opcode"
          else "${it.name} = ${decode(it.type, "$json[\"${it.name}\"]")}"
        }
      return "${model.name}($arguments)"
    }

    val out = StringBuilder()
    out.appendLine("// Generated by :rc-tools:generateRcOperationJson from the protocol's model.")
    out.appendLine("package ee.schimke.composeai.rctools")
    out.appendLine()
    out.appendLine("import ee.schimke.composeai.rcplayer.protocol.*")
    out.appendLine("import kotlinx.serialization.json.*")
    out.appendLine()
    out.appendLine("internal fun writeOperation(operation: RcOperation): JsonObject =")
    out.appendLine("  when (operation) {")
    val (shared, own) = operations.partition { m -> m.properties.any { it.name == "opcode" } }
    for (model in own) {
      val name = model.name.removePrefix("Rc")
      out.appendLine("    is ${model.name} -> write${model.name}(operation)")
    }
    for (model in shared) out.appendLine("    is ${model.name} -> write${model.name}(operation)")
    out.appendLine("    is RcHeader -> error(\"The header is not an operation\")")
    out.appendLine("    else -> fail(\"No JSON form for \${operation::class.simpleName}\")")
    out.appendLine("  }")
    out.appendLine()
    out.appendLine("/** The operation [json] says, or null when no operation is called [name]. */")
    out.appendLine("internal fun readOperation(name: String, json: JsonObject): RcOperation? {")
    out.appendLine("  when (name) {")
    for (model in own) {
      out.appendLine("    \"${model.name.removePrefix("Rc")}\" -> return read${model.name}(json)")
    }
    out.appendLine("  }")
    out.appendLine("  val opcode = sharedOpcodes[name] ?: return null")
    out.appendLine("  return when (json.keys - \"op\") {")
    for (model in shared) {
      val names = model.properties.filter { it.name != "opcode" }.joinToString { "\"${it.name}\"" }
      out.appendLine("    setOf<String>($names) -> ${make(model, "json")}")
    }
    out.appendLine("    else -> fail(\"\$name does not have the fields \${json.keys - \"op\"}\")")
    out.appendLine("  }")
    out.appendLine("}")
    out.appendLine()
    fun fieldsOf(type: String, value: String, says: String) {
      out.appendLine()
      out.appendLine("/** The fields of each operation that hold $says. */")
      out.appendLine("internal val $value: Map<String, Set<String>> = mapOf(")
      for (model in own) {
        val names = model.properties.filter { it.type == type }.joinToString { "\"${it.name}\"" }
        if (names.isEmpty()) continue
        out.appendLine("  \"${model.name.removePrefix("Rc")}\" to setOf($names),")
      }
      out.appendLine(")")
    }
    fieldsOf("String", "textFields", "text a person reads or writes")
    fieldsOf("ByteArray", "byteFields", "bytes")
    for (model in own) {
      val name = model.name.removePrefix("Rc")
      out.appendLine()
      out.appendLine("private fun write${model.name}(o: ${model.name}): JsonObject =")
      out.appendLine("  " + body(model, "o", "\"op\" to JsonPrimitive(\"$name\")"))
      out.appendLine()
      out.appendLine("private fun read${model.name}(json: JsonObject): ${model.name} =")
      out.appendLine("  ${make(model, "json")}")
    }
    for (model in shared) {
      out.appendLine()
      out.appendLine("private fun write${model.name}(o: ${model.name}): JsonObject =")
      out.appendLine("  " + body(model, "o", "\"op\" to JsonPrimitive(sharedName(o.opcode))"))
    }
    while (pending.isNotEmpty()) {
      val type = pending.removeFirst()
      out.appendLine()
      if (type in sealedNames) {
        val subtypes = classes.values.filter { it.name.startsWith("$type.") }
        check(subtypes.isNotEmpty()) { "$type has no subtypes" }
        out.appendLine("private fun write$type(o: $type): JsonObject =")
        out.appendLine("  when (o) {")
        for (model in subtypes) {
          val kind = model.name.substringAfter('.')
          val type = "\"kind\" to JsonPrimitive(\"$kind\")"
          out.appendLine("    is ${model.name} -> ${body(model, "o", type)}")
        }
        out.appendLine("  }")
        out.appendLine()
        out.appendLine("private fun read$type(json: JsonObject): $type =")
        out.appendLine("  when (val kind = json[\"kind\"].string()) {")
        for (model in subtypes) {
          out.appendLine("    \"${model.name.substringAfter('.')}\" -> ${make(model, "json")}")
        }
        out.appendLine("    else -> fail(\"$type has no kind \$kind\")")
        out.appendLine("  }")
      } else {
        val model = classes.getValue(type)
        val function = type.replace(".", "")
        out.appendLine("private fun write$function(o: $type): JsonObject =")
        out.appendLine("  " + body(model, "o", null))
        out.appendLine()
        out.appendLine("private fun read$function(json: JsonObject): $type =")
        out.appendLine("  ${make(model, "json")}")
      }
    }
    val target =
      outputDirectory.file("ee/schimke/composeai/rctools/RcOperationJson.kt").get().asFile
    target.parentFile.mkdirs()
    target.writeText(out.toString())
    logger.info("${operations.size} operations")
  }

  private companion object {
    fun properties(parameters: String): List<Property> {
      val parts = mutableListOf<String>()
      var depth = 0
      var from = 0
      parameters.forEachIndexed { index, c ->
        if (c in "(<[") depth++
        if (c in ")>]") depth--
        if (c == ',' && depth == 0) {
          parts += parameters.substring(from, index)
          from = index + 1
        }
      }
      parts += parameters.substring(from)
      return parts.map(String::trim).filter(String::isNotEmpty).map { part ->
        val match =
          Regex(
              """^(?:@\S+ )*(?:public )?(?:override )?(?:public )?val (\w+): ([^=]+?)(?:\s*=.*)?$""",
              RegexOption.DOT_MATCHES_ALL,
            )
            .find(part) ?: throw GradleException("Not a property: $part")
        Property(match.groupValues[1], match.groupValues[2].trim())
      }
    }
  }
}

val generateRcOperationJson =
  tasks.register<GenerateRcOperationJson>("generateRcOperationJson") {
    description = "Generate each operation's JSON form from the protocol's model."
    group = "build"
    model.from(
      rootProject.fileTree("rc-player/protocol/src/commonMain/kotlin") { include("**/*.kt") },
    )
    outputDirectory.set(layout.buildDirectory.dir("generated/rcOperationJson/commonMain"))
  }

kotlin {
  // `rcrender`: `installJvmDist` writes it with its libraries to build/install.
  jvm {
    binaries {
      executable {
        applicationName.set("rcrender")
        mainClass.set("ee.schimke.composeai.rctools.RcRender")
      }
    }
  }
  linuxX64()
  linuxArm64()
  macosArm64()
  targets.withType<KotlinNativeTarget>().configureEach {
    binaries.executable {
      baseName = "rctools"
      entryPoint = "ee.schimke.composeai.rctools.main"
      // Kotlin/Native links libcrypt.so.1 without using it, and Fedora and Arch do not have it.
      if (target.konanTarget.family == Family.LINUX) linkerOpts("--as-needed")
    }
  }

  sourceSets {
    commonMain {
      kotlin.srcDir(generateRcOperationJson)
      dependencies {
        implementation(project(":rc-player-protocol"))
        implementation(project(":rc-player-edit"))
        implementation(project(":rc-player-edit-stream"))
        implementation(project(":rc-structured-data"))
        implementation(project(":rc-localised-text-edit"))
        implementation(project(":rc-time-series-edit"))
        implementation(project(":rc-live-media-edit"))
        implementation(project(":rc-part-visibility-edit"))
        implementation(libs.kotlinx.coroutines.core)
        implementation(libs.kotlinx.serialization.json)
        implementation(libs.ktor.client.cio)
        implementation(libs.ktor.server.cio)
        implementation(libs.ktor.server.websockets)
      }
    }
    jvmMain.dependencies {
      implementation(project(":rc-player-desktop"))
      // AndroidX's own readers and writers of its JSON, at the `org.json` it builds them with.
      implementation(libs.compose.remote.core)
      implementation(libs.compose.remote.creation.core)
      implementation(libs.remote.generator.json)
      implementation(libs.jackson.jq)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}

// The JVM programs draw with Skia, which is native, and `:rc-player-desktop` brings this machine's.
// To
// pack them for another, `-Prc.tools.platform=linux-arm64` takes that one's instead.
providers.gradleProperty("rc.tools.platform").orNull?.let { platform ->
  val desktop = "org.jetbrains.compose.desktop:desktop-jvm"
  configurations.named("jvmRuntimeClasspath") {
    resolutionStrategy.eachDependency {
      if ("${requested.group}:${requested.name}".startsWith("$desktop-")) {
        useTarget("$desktop-$platform:${requested.version}")
      }
    }
  }
}

// The JSON tools are for a JVM too, so they are more programs in `rcrender`'s directory.
val rcrenderScripts = tasks.named<CreateStartScripts>("startScriptsForJvm")

for ((tool, program) in listOf("json2rc" to "Json2Rc", "rc2json" to "Rc2Json", "rcq" to "RcQ")) {
  val scripts =
    tasks.register<CreateStartScripts>("startScriptsFor$program") {
      applicationName = tool
      mainClass.set("ee.schimke.composeai.rctools.$program")
      classpath = rcrenderScripts.get().classpath
      outputDir = layout.buildDirectory.dir("scripts/$tool").get().asFile
    }
  tasks.named<Sync>("installJvmDist") { from(scripts) { into("bin") } }
}

// The catalog's documents, which `CorpusTest` takes through the tools.
tasks.named<Test>("jvmTest") {
  inputs
    .dir(rootProject.layout.projectDirectory.dir("scripts/rc-catalog-corpus/corpus"))
    .withPathSensitivity(PathSensitivity.RELATIVE)
}
