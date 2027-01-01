#!/usr/bin/env bash
# Fixture tests for maven-publish-plan.sh.
#
# Builds a throwaway repository shaped like this one — a published library, an UNPUBLISHED module
# that depends on it, a published dist that packages the unpublished one, and dists that read
# directories outside their own — tags it, then checks which modules the plan publishes after each
# kind of change. Runs against a `--manifest`, so it never talks to Maven Central.
#
# The first two cases are the ones #512 found shipping stale to Central: `rc-player-wasm-dist`
# (through the unpublished `:rc-player-wasm`) and `remote-compose-player-js-dist` (through a sibling
# directory with no build file).

set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
plan="${repo_root}/.github/scripts/maven-publish-plan.sh"
fixture=$(mktemp -d)
trap 'rm -rf "${fixture}"' EXIT

g() { git -C "${fixture}/repo" -c user.name=fixture -c user.email=fixture@example.invalid \
  -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }

published() {
  # published <dir> <artifactId> [extra build-file lines...]
  local dir="$1" aid="$2"
  shift 2
  mkdir -p "${fixture}/repo/${dir}/src"
  echo "// ${aid}" >"${fixture}/repo/${dir}/src/Main.kt"
  {
    echo 'plugins { id("composeai.maven-publishing") }'
    printf '%s\n' "$@"
    echo "composeAiMavenPublishing { coordinates(artifactId = \"${aid}\") }"
  } >"${fixture}/repo/${dir}/build.gradle.kts"
}

mkdir -p "${fixture}/repo"
g init -q -b main
cat >"${fixture}/repo/settings.gradle.kts" <<'EOF'
include(":lib")

project(":lib").projectDir = file("lib")

include(":app")

project(":app").projectDir = file("app")

include(":app-dist")

project(":app-dist").projectDir = file("app-dist")

include(":js-dist")

project(":js-dist").projectDir =
  file("third_party/js-dist")

include(":literal-dist")

project(":literal-dist").projectDir = file("literal-dist")

include(":other")

project(":other").projectDir = file("other")
EOF
published lib lib
# Unpublished, like `:rc-player-wasm`: no maven-publishing plugin, depends on a published module.
mkdir -p "${fixture}/repo/app/src"
echo '// app' >"${fixture}/repo/app/src/Main.kt"
echo 'dependencies { implementation(project(":lib")); implementation(libs.okio) }' >"${fixture}/repo/app/build.gradle.kts"
# Packages the unpublished module's output, like `:rc-player-wasm-dist`.
published app-dist app-dist 'tasks.register("zip") { dependsOn(":app:dist"); from(project(":app").layout.buildDirectory) }'
# Reads a sibling directory by a path the scan cannot see: covered only by EXTRA_INPUTS.
published third_party/js-dist remote-compose-player-js-dist 'val base = ".."' 'from(layout.projectDirectory.dir(base + "/remote-compose-player/dist"))'
mkdir -p "${fixture}/repo/third_party/remote-compose-player/dist"
echo 'bundle v1' >"${fixture}/repo/third_party/remote-compose-player/dist/bundle.js"
# Reads a sibling directory through a `"../…"` literal, like `:third-party-rc-embedded-player-jvm`.
published literal-dist literal-dist 'sourceSets { main { srcDir("../vendored/src") } }'
mkdir -p "${fixture}/repo/vendored/src"
echo '// vendored' >"${fixture}/repo/vendored/src/V.kt"
# Names `:lib` only in comments, which are not dependencies (compose-preview-daemon#197's
# displayfilter connector): a `lib` change must not reach `other`.
published other other '// mirrors api(project(":lib")) in its sibling' '/* project(":lib") */' 'dependencies { api(libs.composeai.daemon.protocol) }'
# Three published modules, each linking to the one before: `core` with an API dump, `mid`, `top`. And
# `reader`, which reads `:core`'s version, as `:rc-player-aot-gradle-plugin` does.
for m in core mid top reader; do
  printf '\ninclude(":%s")\n\nproject(":%s").projectDir = file("%s")\n' "${m}" "${m}" "${m}" >>"${fixture}/repo/settings.gradle.kts"
done
published core core
published mid mid 'dependencies { api(project(":core")) }'
published top top 'dependencies { implementation(project(":mid")) }'
published reader reader 'val v = project(":core").version'
core="${fixture}/repo/core"
mkdir -p "${core}/api/jvm" "${core}/src/commonMain/kotlin" "${core}/src/androidMain/kotlin" "${fixture}/repo/mid/api"
cat >"${core}/src/commonMain/kotlin/Core.kt" <<'EOF'
import old.TOKEN
import old.emit

public const val LIMIT: Int = BASE + 1

private const val BASE = 4

private const val BORROWED = TOKEN

private const val UNUSED = 1

public inline fun twice(
  block: () -> Unit
) {
  block()
  block()
}

public class Low(
  public val a: Int
) {
  public companion object {
    public const val VALUE: Int = 10
  }
}

public class High(
  public val b: Int
) {
  public companion object {
    public const val VALUE: Int = 20
  }
}

public inline fun note() {
  emit("/* old */") // says so
}

public fun size(): Int {
  return 1
}
EOF
echo 'internal fun now() = 1' >"${core}/src/androidMain/kotlin/Now.kt"
cat >"${core}/api/core.klib.api" <<'EOF'
// Klib ABI Dump
// Targets: [iosArm64, wasmJs]
// Library unique name: <core>
abstract interface core/Listener { // core/Listener|null[0]
    abstract fun changed() // core/Listener.changed|changed(){}[0]
}
final class core/Thing { // core/Thing|null[0]
    final fun size(): kotlin/Int // core/Thing.size|size(){}[0]
}
EOF
printf '%s\n' 'public final class core/Thing {' '	public final fun size ()I' '}' >"${core}/api/jvm/core.api"
echo '// Klib ABI Dump' >"${fixture}/repo/mid/api/mid.klib.api"
mkdir -p "${fixture}/repo/gradle" "${fixture}/repo/build-logic/src/main/kotlin" "${fixture}/repo/build-logic/src/test/kotlin"
cat >"${fixture}/repo/gradle/libs.versions.toml" <<'EOF'
[versions]
junit-bom = "6.0.0"
kotlinCore = "2.1.0"
okio = "3.9.0"
ktfmt = "0.28.0"
composeai-contracts = "3.0.0"
unused = "1.0"

[libraries]
junit-bom = { module = "org.junit:junit-bom", version.ref = "junit-bom" }
okio = { module = "com.squareup.okio:okio", version.ref = "okio" }
kotlin-stdlib = { module = "org.jetbrains.kotlin:kotlin-stdlib", version.ref = "kotlinCore" }
composeai-daemon-protocol = { module = "ee.schimke.composeai:daemon-protocol", version.ref = "composeai-contracts" }

[plugins]
ktfmt = { id = "com.ncorti.ktfmt.gradle", version.ref = "ktfmt" }
EOF
cat >"${fixture}/repo/build-logic/src/main/kotlin/Conventions.kt" <<'EOF'
// Reads the Kotlin version off the catalog.
fun kotlinVersion(libs: Any) = find(libs, "kotlinCore")
fun ktfmtVersion(libs: Any) = find(libs, "ktfmt")
EOF
ids="${fixture}/repo/build-logic/src/main/kotlin/ee/schimke/composeai/buildlogic"
mkdir -p "${ids}"
cat >"${ids}/PublishedArtifactIds.kt" <<'EOF'
object PublishedArtifactIds {
  val byProjectPath = mapOf(
      ":lib" to "lib",
      ":other" to "other",
  )
}
EOF
mkdir -p "${fixture}/repo/gradle/wrapper"
echo 'distributionUrl=gradle-9.9.3' >"${fixture}/repo/gradle/wrapper/gradle-wrapper.properties"
echo 'rootProject.name = "build-logic"' >"${fixture}/repo/build-logic/settings.gradle.kts"
echo 'class ConventionsTest' >"${fixture}/repo/build-logic/src/test/kotlin/ConventionsTest.kt"
cat >"${fixture}/repo/build.gradle.kts" <<'EOF'
// The root build.
plugins { id("base") }
apply(from = "root-tasks.gradle.kts")
EOF
echo 'tasks.register("publishPlayers")' >"${fixture}/repo/root-tasks.gradle.kts"
mkdir -p "${fixture}/repo/docs"
echo 'docs' >"${fixture}/repo/docs/README.md"
printf '%s\n' 'dependencies {' '  testImplementation(libs.junit.bom)' '}' >> "${fixture}/repo/lib/build.gradle.kts"
cat >"${fixture}/repo/build-logic/src/main/kotlin/TestConventions.kt" <<'EOF'
// test-only: begin
fun junit(libs: Any) = add("testImplementation", find(libs, "junit-bom"))
// test-only: end
fun configureTests() {
  tasks.withType<Test>().configureEach { useJUnit() }
  tasks.withType<Test>().configureEach {
    systemProperty("history", "true")
  }
}
EOF
[ -f "${fixture}/repo/build-logic/build.gradle.kts" ] || echo 'plugins { `kotlin-dsl` }' >"${fixture}/repo/build-logic/build.gradle.kts"
g add -A
g commit -q -m base
g tag v1.0.0

cat >"${fixture}/manifest.json" <<'EOF'
{"modules": {"lib": "1.0.0", "app-dist": "1.0.0", "remote-compose-player-js-dist": "1.0.0",
             "literal-dist": "1.0.0", "other": "1.0.0",
             "core": "1.0.0", "mid": "1.0.0", "top": "1.0.0", "reader": "1.0.0"}}
EOF

failures=0
check() {
  # check [--released] <name> <expected, space-separated> <change command...>
  #
  # --released tags the change as v1.1.0 and records every module as published there, so nothing
  # has changed since any baseline: whatever still publishes is publishing because the plan could
  # not tell, which is what the fail-open cases need to isolate.
  local released=false
  if [ "$1" = "--released" ]; then released=true; shift; fi
  local name="$1" expected="$2" manifest="${fixture}/manifest.json"
  shift 2
  g checkout -q --detach v1.0.0
  (cd "${fixture}/repo" && "$@")
  g add -A
  g commit -q -m "${name}"
  if [ "${released}" = true ]; then
    g tag -f v1.1.0 >/dev/null
    manifest="${fixture}/manifest-1.1.0.json"
    sed 's/1\.0\.0/1.1.0/g' "${fixture}/manifest.json" >"${manifest}"
  fi
  local actual
  if ! actual=$(cd "${fixture}/repo" && "${plan}" --head HEAD --manifest "${manifest}" 2>"${fixture}/stderr" | paste -sd' ' -); then
    echo "FAIL ${name}: plan exited non-zero" >&2
    cat "${fixture}/stderr" >&2
    failures=$((failures + 1))
    return
  fi
  if [ "${actual}" = "${expected}" ]; then
    echo "ok   ${name}: ${actual:-<none>}"
  else
    echo "FAIL ${name}: expected '${expected:-<none>}', got '${actual:-<none>}'" >&2
    cat "${fixture}/stderr" >&2
    failures=$((failures + 1))
  fi
}

check "library change reaches a dist through an unpublished module" "app-dist lib" \
  sh -c 'echo "// changed" >>lib/src/Main.kt'
check "unpublished module change reaches the dist that packages it" "app-dist" \
  sh -c 'echo "// changed" >>app/src/Main.kt'
check "declared extra input dirties js-dist" "remote-compose-player-js-dist" \
  sh -c 'echo "bundle v2" >third_party/remote-compose-player/dist/bundle.js'
check "a \"../\" literal in the build file is an input" "literal-dist" \
  sh -c 'echo "// changed" >>vendored/src/V.kt'
check "a change outside every input publishes nothing" "" \
  sh -c 'echo "more docs" >>docs/README.md'
check --released "an unresolvable project edge fails open" "app-dist" \
  sh -c 'echo "dependencies { implementation(project(\":missing\")) }" >>app/build.gradle.kts'
check --released "an input escaping the repository fails open" "other" \
  sh -c 'echo "val x = file(\"../../outside\")" >>other/build.gradle.kts'

check "a catalog entry an unpublished module uses publishes the dist packaging it" "app-dist" \
  sed -i 's/okio = "3.9.0"/okio = "3.10.0"/' gradle/libs.versions.toml
new_short_entry() { sed -i '/^okio = { module/i composeai-daemon = { module = "a:b", version = "1" }' gradle/libs.versions.toml; }
check "a new entry whose name starts one in use: nothing publishes" "" new_short_entry
new_entry_by_name() { sed -i '/^okio = { module/i fresh = { module = "a:b", version = "1" }' gradle/libs.versions.toml; echo 'val l = catalog.findLibrary("fresh")' >>other/build.gradle.kts; }
check "a new entry and the module that starts using it: it publishes" "other" new_entry_by_name
renamed_entry() { sed -i 's/^composeai-daemon-protocol = .*/composeai_daemon-protocol = { module = "a:b", version = "2" }/' gradle/libs.versions.toml; }
check "an entry renamed without changing its accessor: what uses it publishes" "other" renamed_entry
platforms() { echo 'tasks.withType<Test>()' >gradle/robolectric-platforms.gradle.kts; }
check "a shared script that only sets up tests: nothing publishes" "" platforms
other_script() { echo 'tasks.withType<Jar>()' >gradle/other.gradle.kts; }
check "any other shared script: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" other_script
check "a catalog entry nobody uses publishes nothing" "" \
  sed -i 's/unused = "1.0"/unused = "2.0"/' gradle/libs.versions.toml
check "a catalog entry build-logic reads publishes everything" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" \
  sed -i 's/kotlinCore = "2.1.0"/kotlinCore = "2.2.0"/' gradle/libs.versions.toml
check "a sibling coordinate is a floor, not an input (v2.0.3)" "" \
  sed -i 's/composeai-contracts = "3.0.0"/composeai-contracts = "3.1.0"/' gradle/libs.versions.toml
check "a build-logic test change publishes nothing" "" \
  sh -c 'echo "class AnotherTest" >>build-logic/src/test/kotlin/ConventionsTest.kt'
check "a build-logic main change publishes everything" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" \
  sh -c 'echo "val x = 1" >>build-logic/src/main/kotlin/Conventions.kt'
check "a comment-only root build edit publishes nothing" "" \
  sed -i 's|// The root build.|// The root build, reworded.|' build.gradle.kts
check "release wiring in root-tasks.gradle.kts publishes nothing" "" \
  sh -c 'echo "tasks.register(\"printPublishSet\")" >>root-tasks.gradle.kts'

# Build-only changes: what runs the build, and lists of modules that gained an entry.
all="app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top"
ids_file=build-logic/src/main/kotlin/ee/schimke/composeai/buildlogic/PublishedArtifactIds.kt
check "a Gradle wrapper bump publishes nothing" "" \
  sed -i 's/9.9.3/9.9.4/' gradle/wrapper/gradle-wrapper.properties
check "build-logic's settings publish nothing" "" \
  sh -c 'echo "// x
include(\":y\")" >>build-logic/settings.gradle.kts'
check "a ktfmt bump publishes nothing" "" \
  sed -i 's/ktfmt = "0.28.0"/ktfmt = "0.29.0"/' gradle/libs.versions.toml
check "a new published module publishes only itself" "fresh" \
  sh -c "mkdir fresh && printf '%s\n' 'plugins { id(\"composeai.maven-publishing\") }' 'x(artifactId = \"fresh\")' >fresh/build.gradle.kts &&
    printf '%s\n' 'include(\":fresh\")' '' 'project(\":fresh\").projectDir =' '  file(\"fresh\")' >>settings.gradle.kts &&
    sed -i 's/      \":other\" to \"other\",/&\n      \":fresh\" to \"fresh\",/' ${ids_file}"
check "a changed artifact id publishes everything" "${all}" \
  sed -i 's/":other" to "other"/":other" to "renamed"/' "${ids_file}"
check "a removed artifact id publishes everything" "${all}" \
  sed -i '/":other" to "other"/d' "${ids_file}"
check "other code beside the artifact ids publishes everything" "${all}" \
  sh -c "echo 'val x = 1' >>${ids_file}"
check "a moved project directory publishes everything" "${all}" \
  sh -c 'git mv other moved && sed -i "s/file(\"other\")/file(\"moved\")/" settings.gradle.kts'

# `:plain` uses its default directory; giving it one that already existed redirects its inputs.
redirect() {
  mkdir -p plain elsewhere
  echo 'include(":plain")' >>settings.gradle.kts
  echo '// plain' | tee plain/build.gradle.kts >elsewhere/build.gradle.kts
  git add -A && git -c user.name=f -c user.email=f@example.invalid commit -q -m plain && git tag -f v1.0.1 >/dev/null
  echo 'project(":plain").projectDir = file("elsewhere")' >>settings.gradle.kts
}
sed 's/1\.0\.0/1.0.1/g' "${fixture}/manifest.json" >"${fixture}/manifest-1.0.1.json"
mv "${fixture}/manifest.json" "${fixture}/manifest-1.0.0.json"
cp "${fixture}/manifest-1.0.1.json" "${fixture}/manifest.json"
check "a directory given to an existing project publishes everything" "${all}" redirect
cp "${fixture}/manifest-1.0.0.json" "${fixture}/manifest.json"

# A test-only change publishes nothing: no artifact carries a test source set. Covers the JVM
# `src/test` and the KMP `…Test` source sets, in published and unpublished projects alike.
check "a test-source-only change publishes nothing" "" \
  sh -c 'mkdir -p lib/src/commonTest lib/src/jvmTest app/src/test other/src/iosTest other/src/iosArm64Test app-dist/src/wasmJsTest app/src/androidHostTest &&
    echo "class LibTest" >lib/src/commonTest/LibTest.kt &&
    echo "class LibJvmTest" >lib/src/jvmTest/LibJvmTest.kt &&
    echo "class AppTest" >app/src/test/AppTest.kt &&
    echo "class AppHostTest" >app/src/androidHostTest/AppHostTest.kt &&
    echo "class OtherTest" >other/src/iosTest/OtherTest.kt &&
    echo "class OtherArmTest" >other/src/iosArm64Test/OtherArmTest.kt &&
    echo "class DistTest" >app-dist/src/wasmJsTest/DistTest.kt'
# ...but `src/testFixtures` is published as a variant by `java-test-fixtures`, so it counts.
check "a testFixtures change publishes" "app-dist lib" \
  sh -c 'mkdir -p lib/src/testFixtures && echo "class LibFixture" >lib/src/testFixtures/LibFixture.kt'
# A test change beside a main change still publishes the module.
check "a test change beside a main change publishes" "app-dist lib" \
  sh -c 'mkdir -p lib/src/commonTest lib/src/commonMain &&
    echo "class LibTest" >lib/src/commonTest/LibTest.kt && echo "class Lib" >lib/src/commonMain/Lib.kt'
# A main file moved into a test source set is still a deletion from main (`--no-renames`).
check "a main file moved into a test source set publishes" "app-dist lib" \
  sh -c 'mkdir -p lib/src/test && git mv lib/src/Main.kt lib/src/test/Main.kt'
# Only a PROJECT's test source sets are excluded: a directory packaged through a `"../…"` literal
# (`srcDir("../vendored/src")`) compiles its `test/` subdirectory into main.
check "a test-named directory under a packaged input still publishes" "literal-dist" \
  sh -c 'mkdir -p vendored/src/test && echo "// vendored" >vendored/src/test/T.kt'

# Test wiring in shared build files. compose-ai-tools' move to JUnit 6 (2.115.4) changed no artifact and
# would have published all 32 modules. What is between `// test-only: begin` and `// test-only: end`
# is left out of the comparison; anything in doubt still publishes everything.
marked_edit() {
  sed -i 's/"testImplementation"/"testRuntimeOnly"/' build-logic/src/main/kotlin/TestConventions.kt
}
check "an edit inside a test-only region: nothing publishes" "" marked_edit
marked_new() {
  printf '%s\n' '// test-only: begin' 'fun launcher() = add("testRuntimeOnly", "launcher")' '// test-only: end' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "new wiring between markers, beside code that stays: nothing publishes" "" marked_new
marked_new_file() {
  printf '%s\n' '// test-only: begin' 'package conventions' 'class JUnitPlugin { fun x() = 1 }' '// test-only: end' > build-logic/src/main/kotlin/JUnitPlugin.kt
}
check "a new build-logic file that is all test wiring: nothing publishes" "" marked_new_file
marking_existing() {
  sed -i -e 's|^  tasks.withType<Test>().configureEach {$|  // test-only: begin\n&|' -e 's|^  }$|&\n  // test-only: end|' build-logic/src/main/kotlin/TestConventions.kt
}
check "markers put around wiring that was already there: nothing publishes" "" marking_existing
junit_line() {
  sed -i -e '/useJUnit()/d' build-logic/src/main/kotlin/TestConventions.kt
}
check "the one-line JUnit choice going, with its import: nothing publishes" "" junit_line
marked_catalog() {
  sed -i 's/junit-bom = "6.0.0"/junit-bom = "6.1.0"/' gradle/libs.versions.toml
}
check "a catalog entry only a test-only region uses: nothing publishes" "" marked_catalog
unmarked_edit() {
  sed -i 's/"history", "true"/"history", "false"/' build-logic/src/main/kotlin/TestConventions.kt
}
check "test wiring changed outside the markers: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" unmarked_edit
marked_and_code() {
  sed -i 's/"testImplementation"/"testRuntimeOnly"/' build-logic/src/main/kotlin/TestConventions.kt && echo 'val x = 1' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a test-only edit beside a real one: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_and_code
marked_unclosed() {
  printf '%s\n' '// test-only: begin' 'val x = 1' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a region with no end: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_unclosed
marked_compiler() {
  printf '%s\n' '// test-only: begin' 'fun flags() = compilerOptions.add("-X")' '// test-only: end' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a region that sets compiler options: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_compiler
marked_dependency() {
  printf '%s\n' '// test-only: begin' 'fun dep() = add("implementation", "okio")' '// test-only: end' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a region that adds a dependency modules ship: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_dependency
marked_test_fixtures() {
  printf '%s\n' '// test-only: begin' 'fun dep() = add("testFixturesImplementation", "okio")' '// test-only: end' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a region that adds a dependency of test fixtures, which are published: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_test_fixtures
marked_line_elsewhere() {
  sed -n 's/^fun junit(/&/p' build-logic/src/main/kotlin/TestConventions.kt > line.tmp && cat line.tmp >> build-logic/src/main/kotlin/TestConventions.kt && rm line.tmp
}
check "a marked region's line added again outside the markers: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_line_elsewhere
marked_unbalanced() {
  printf '%s\n' '// test-only: begin' 'fun open() {' '// test-only: end' '}' >> build-logic/src/main/kotlin/TestConventions.kt
}
check "a region that splits a block: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_unbalanced
code_moved_out() {
  sed -i -e '/^\/\/ test-only: /d' -e 's/"testImplementation"/"api"/' build-logic/src/main/kotlin/TestConventions.kt
}
check "code moved out of a region: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" code_moved_out
marked_framework_plugin() {
  printf '%s\n' '// test-only: begin' 'dependencies { implementation("de.infix.testBalloon:plugin:1") }' '// test-only: end' >> build-logic/build.gradle.kts
}
check "a test framework's plugin, marked, on build-logic's class path: nothing publishes" "" marked_framework_plugin
marked_other_plugin() {
  printf '%s\n' '// test-only: begin' 'dependencies { implementation("com.android.tools.build:gradle:9") }' '// test-only: end' >> build-logic/build.gradle.kts
}
check "any other plugin there, marked or not: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" marked_other_plugin
framework_plugin_opens_block() {
  printf '%s\n' 'plugins {' '  `kotlin-dsl`' '  // test-only: begin' '  id("de.infix.testBalloon") version "1"' '  // test-only: end' '}' > build-logic/build.gradle.kts
}
check "a one-line plugins block opened up for a marked test plugin: nothing publishes" "" framework_plugin_opens_block
other_plugin_opens_block() {
  printf '%s\n' 'plugins {' '  `kotlin-dsl`' '  id("com.example.shrink") version "1"' '}' > build-logic/build.gradle.kts
}
check "the same for any other plugin: everything publishes" "app-dist core lib literal-dist mid other reader remote-compose-player-js-dist top" other_plugin_opens_block
module_wiring() {
  printf '%s\n' 'alias(libs.plugins.testballoon)' 'testImplementation(kotlin("test"))' 'commonTestImplementation(libs.okio)' >> lib/build.gradle.kts
}
check "a module's build script gaining a test framework and a test dependency: nothing publishes" "" module_wiring
module_wiring_and_code() {
  printf '%s\n' 'testImplementation(kotlin("test"))' 'implementation(kotlin("reflect"))' >> lib/build.gradle.kts
}
check "the same beside a dependency the module ships: it publishes" "app-dist lib" module_wiring_and_code
module_test_fixtures_dependency() {
  echo 'testFixturesImplementation(kotlin("test"))' >> lib/build.gradle.kts
}
check "a dependency of test fixtures, which are published: it publishes" "app-dist lib" module_test_fixtures_dependency

# What a dependent can see of a module it links to. `reader` isn't linked to `core`, so it always
# publishes with it.
core_kt=core/src/commonMain/kotlin/Core.kt
core_body() { sed -i 's/return 1/return 2/' "${core_kt}"; }
check "a change inside a dependency: its dependents are skipped" "core reader" core_body
core_inline() { sed -i '0,/  block()/s//  block(); block()/' "${core_kt}"; }
check "an inline function's body: every module above publishes" "core mid reader top" core_inline
core_import() { sed -i 's/import old.emit/import new.emit/' "${core_kt}"; }
check "an import an inline function may use: every module above publishes" "core mid reader top" core_import
core_import_private() { sed -i 's/import old.TOKEN/import new.TOKEN/' "${core_kt}"; }
check "an import a private constant uses: every module above publishes" "core mid reader top" core_import_private
core_import_unused() { sed -i 's/^import old.emit/&\nimport other.thing/' "${core_kt}"; }
check "an import no inline function names: its dependents are skipped" "core reader" core_import_unused
core_import_operator() { sed -i 's/^import old.emit/&\nimport other.plus/' "${core_kt}"; }
check "an imported operator, which nothing names: every module above publishes" "core mid reader top" core_import_operator
core_string() { sed -i 's/old \*/new */' "${core_kt}"; }
check "a comment marker inside an inline function's string: every module above publishes" "core mid reader top" core_string
core_comment() { sed -i 's|^public inline fun twice|/** Runs [block]\n * twice. */\n&|; s|^  block()$|  // Once.\n&|' "${core_kt}"; }
check "comment lines in and above an inline function: its dependents are skipped" "core reader" core_comment
core_const() { sed -i 's/BASE + 1/BASE + 2/' "${core_kt}"; }
check "a public constant's value: every module above publishes" "core mid reader top" core_const
core_private_const() { sed -i 's/BASE = 4/BASE = 5/' "${core_kt}"; }
check "a private constant a public one is made from: every module above publishes" "core mid reader top" core_private_const
core_swap() { sed -i 's/Int = 10$/Int = 0/; s/Int = 20$/Int = 10/; s/Int = 0$/Int = 20/' "${core_kt}"; }
check "two constants of one name trading values: every module above publishes" "core mid reader top" core_swap
core_unused_const() { sed -i 's/UNUSED = 1/UNUSED = 2/' "${core_kt}"; }
check "a private constant nothing else names: its dependents are skipped" "core reader" core_unused_const
core_new_const() { printf '%s\n' '' 'public const val ADDED: Int = 1' >>"${core_kt}"; }
check "a new constant: its dependents are skipped" "core reader" core_new_const
core_android() { echo 'internal fun now() = 2' >core/src/androidMain/kotlin/Now.kt; }
check "a file the klib dump doesn't cover: every module above publishes" "core mid reader top" core_android
core_script() { echo 'dependencies { api("a:b:1") }' >>core/build.gradle.kts; }
check "a dependency's build script: every module above publishes" "core mid reader top" core_script
core_profile() { mkdir -p core/src/androidMain/generated/baselineProfiles && echo 'HSPL' >core/src/androidMain/generated/baselineProfiles/baseline-prof.txt; }
check "a dependency's baseline profile: its dependents are skipped" "core reader" core_profile
api_member() { sed -i '/final fun size/a\    final fun more() // core/Thing.more|more(){}[0]' core/api/core.klib.api; }
check "a new member of a class: its dependents are skipped" "core reader" api_member
api_overload() { sed -i '/final fun size/a\    final fun size(kotlin/Int): kotlin/Int // core/Thing.size|size(kotlin.Int){}[0]' core/api/core.klib.api; }
check "a new overload: every module above publishes" "core mid reader top" api_overload
api_interface_member() { sed -i '/abstract fun changed/a\    open fun gone() // core/Listener.gone|gone(){}[0]' core/api/core.klib.api; }
check "a new member of an interface: every module above publishes" "core mid reader top" api_interface_member
api_abstract_member() { sed -i '/public final fun size/a\	public abstract fun more ()I' core/api/jvm/core.api; }
check "a new abstract member of a class: every module above publishes" "core mid reader top" api_abstract_member
api_nested_type() { sed -i '/abstract fun changed/a\    final class Nested { // core/Listener.Nested|null[0]\n        final fun a() // core/Listener.Nested.a|a(){}[0]\n    }' core/api/core.klib.api; }
check "a new type nested in an interface: its dependents are skipped" "core reader" api_nested_type
api_new_interface() { printf '%s\n' 'public abstract interface class core/New {' '	public abstract fun a ()V' '}' >>core/api/jvm/core.api; }
check "a new interface: its dependents are skipped" "core reader" api_new_interface
api_removed() { sed -i '/public final fun size/d' core/api/jvm/core.api; }
check "a member removed: every module above publishes" "core mid reader top" api_removed
api_targets() { sed -i 's/^    final fun size/    \/\/ Targets: [wasmJs]\n&/' core/api/core.klib.api; }
check "a member no longer on every target: every module above publishes" "core mid reader top" api_targets
no_dump_change() { echo '// changed' >lib/src/Main.kt; }
check "a module's own change with no dependents that link to it" "app-dist lib" no_dump_change
mid_no_dump() { sed -i 's/plugins/ plugins/' mid/build.gradle.kts; mkdir -p mid/src/commonMain/kotlin; echo 'val a = 1' >mid/src/commonMain/kotlin/M.kt; git rm -q --cached mid/api/mid.klib.api; rm mid/api/mid.klib.api; }
check "a dependency with no klib dump: its dependents publish" "mid top" mid_no_dump

# A dependent skipped at one release is compared with its own last release at the next. `core` last
# published at v1.1.0, which changed an inline function `mid` and `top` are still built without.
g checkout -q --detach v1.0.0
(cd "${fixture}/repo" && core_inline)
g commit -q -a -m "inline change"
g tag -f v1.1.0 >/dev/null
sed 's/"core": "1\.0\.0"/"core": "1.1.0"/; s/"reader": "1\.0\.0"/"reader": "1.1.0"/' "${fixture}/manifest.json" >"${fixture}/manifest-gap.json"
gap=$(cd "${fixture}/repo" && "${plan}" --head HEAD --manifest "${fixture}/manifest-gap.json" 2>/dev/null | paste -sd' ' -)
if [ "${gap}" = "mid top" ]; then
  echo "ok   a change the dependency already published reaches dependents that did not: ${gap}"
else
  echo "FAIL a change the dependency already published reaches dependents that did not: got '${gap}'" >&2
  failures=$((failures + 1))
fi

if [ "${failures}" -ne 0 ]; then
  echo "${failures} publish-plan fixture case(s) failed" >&2
  exit 1
fi
