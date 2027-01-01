#!/usr/bin/env bash
# Decide which modules a release actually has to publish.
#
# Until now every release uploaded all 8 coordinates at the tag, whether or not a byte of them
# changed. Each coordinate-publish is 20 files against an org-wide Maven Central file-count limit
# that all of yschimke's publishing repositories share (yschimke/compose-ai-tools#4772), and the
# KMP modules here multiply that: `rc-player-compose` alone ships Android, JVM, wasm and five Apple
# variants. Replaying the whole set 19 times over the last 30 days is most of this repository's
# share of that limit.
#
# Measured over v1.54.0..v1.63.0 — 19 release intervals, 152 module-publications — these rules
# would have published 57 of them: 38%. The remaining 62% was bytes nobody touched.
#
# Ported from compose-preview-daemon, where the same script runs; the rules below are its rules.
#
# A module is published when:
#
#   1. a file under it changed since the tag IT last published at (not since the last release —
#      a module skipped for three releases is compared against its own baseline, so nothing is
#      ever missed by a gap), other than in a test source set (see TEST_SOURCE), or
#   2. a module it depends on changed in a way it can see (see "WHAT A DEPENDENT CAN SEE"), or
#   3. a shared build input changed, which can move every artifact at once, or
#   4. the version catalog changed an entry used by a build script among its inputs (a catalog
#      entry that a shared build file uses is rule 3 instead, and publishes everything).
#
# Rules 3 and 4 follow compose-preview-daemon's copy of this script (#193, #194), measured against
# this repository's releases since the plan landed (v1.64.0..v2.0.3, where 10 of 16 releases
# published every module):
#
#   - `build-logic/src/test/**`, whole-line comment and whitespace edits to shared Kotlin files, and
#     anything in VERIFICATION_ONLY never reach an artifact.
#   - SIBLING COORDINATES ARE FLOORS, NOT INPUTS. A catalog entry naming another
#     `ee.schimke.composeai` coordinate (compose-preview-contracts, compose-preview-daemon) is
#     ignored. A bump changes no byte built here, only the minimum version the POMs name: Gradle
#     resolves the highest one in the graph and consumers align through each repository's BOM. A
#     sibling VERSION a build script reads as a value stays an input, since it can be baked into an
#     artifact. v2.0.3 was a contracts bump and nothing else, and republished every player.
#   - Release wiring lives in `root-tasks.gradle.kts`, outside the shared set: it decides which
#     tasks run, not what they build.
#   - BUILD-ONLY CHANGES ARE NOT INPUTS. The Gradle wrapper and `build-logic/settings.gradle.kts`
#     choose what runs the build, not what goes in an artifact, and a ktfmt bump only reformats
#     source. A new entry in a list of modules (`settings.gradle.kts`, `PublishedArtifactIds.kt`)
#     publishes the module it names, which Central has never seen, and no other; changing or
#     removing an entry still publishes everything.
#
# Dependency scans read code, not comments: a `project(":…")` named in prose is not an edge.
#
# "A file under it" means every input the module packages, not just its own directory (#512). A
# module's inputs are the directories of every project in its transitive project-dependency
# closure — followed through UNPUBLISHED projects too, and stopping at the published ones it only links
# to — plus any path outside its directory that it reads. Two published modules went stale on Central without this:
#
#   - `rc-player-wasm-dist` zips `:rc-player-wasm`, which is unpublished and depends on
#     `:rc-player-compose`. Rule 2 only walks published edges, so a compose-only release (v1.71.0,
#     v1.75.0) left Central's wasm-dist built from the previous compose code.
#   - `remote-compose-player-js-dist` packages `../remote-compose-player/dist`, a sibling directory
#     with no build file, so no project edge reaches it at all.
#
# Paths outside a project's directory are picked up from `"../…"` literals in its build file, and
# anything a build file cannot express that way is declared in EXTRA_INPUTS below. A dependency on
# a project path this script cannot resolve, or an input path that escapes the repository, makes
# every published module that reaches it publish.
#
# TEST WIRING IN SHARED BUILD FILES IS NOT AN INPUT. What a build file has between
# `// test-only: begin` and `// test-only: end` chooses how tests run, so changing it publishes
# nothing, and neither does bumping a catalog entry a shared file names only there. Moving to JUnit 6
# changed no artifact, yet made compose-ai-tools 2.115.4 publish all 32 modules instead of 8. A region with no
# end, or one naming anything an artifact or a POM could carry (see SHIPPED), counts as usual.
# A module's own build script is compared the same way, so adding a test framework to it, or a
# dependency of its tests, does not publish the module (see TEST_ONLY_LINE).
#
# WHAT A DEPENDENT CAN SEE. A module that only calls another one links to it when the app runs, so
# rebuilding it against a dependency with the same API writes the same artifact. Such a dependent is
# skipped, and keeps the version it has. Its POM names the older dependency, which is on Central, and
# a consumer gets the newer one from the BOM. One that doesn't use the BOM gets it only by naming it.
#
# The API is what the dumps in `api/` record. It may grow, since what is new can't be in an artifact
# built before it, with two exceptions. A new member of an interface, or a new abstract one of a
# class, needs whatever implements or delegates to it built again. And a new overload of a function
# can take over calls to it.
#
# The dumps leave out what a dependent's artifact can hold a copy of: the bodies of inline functions,
# the values of constants, and typealiases. They also record no nullability for `androidMain` and
# `jvmMain`. So a dependent is skipped only when, since its OWN last release, every changed file of the
# dependency is Kotlin in a source set the klib dump covers, the dumps only grew in that way, and every
# such declaration is as it was. That has to hold for every module below the dependent, since inlined
# code can come through one.
#
# Checked on what v4.13.0..v4.21.2 published: of the artifacts these rules would have skipped, 320 were
# compared with the release before, and every file in each was the same.
#
# This applies to a plain `api(project(":…"))` or `implementation(project(":…"))` between published
# modules. Any other use of a project (packaging it, reading its version) publishes the dependent
# whenever that project does, and so does an unpublished module in between.
#
# Every uncertainty resolves to "publish". Central refuses a second upload of a version, so an
# unnecessary publish costs quota while a wrongly-skipped one is unrepairable.
#
# Usage: maven-publish-plan.sh --head <ref> [--manifest <path>] [--from-bom]
#   --from-bom: read the published versions from the BOM, for an estimate. See `published_versions`.
# Output: one artifact id per line, on stdout. Diagnostics go to stderr.
set -euo pipefail

HEAD_REF=""
MANIFEST=""
WRITE_MANIFEST=""
FROM_BOM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --head) HEAD_REF="$2"; shift 2 ;;
    --manifest) MANIFEST="$2"; shift 2 ;;
    --write-manifest) WRITE_MANIFEST="$2"; shift 2 ;;
    --from-bom) FROM_BOM=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$HEAD_REF" ] || { echo "--head is required" >&2; exit 2; }
[ -z "$MANIFEST" ] || [ -f "$MANIFEST" ] || { echo "no manifest at $MANIFEST" >&2; exit 2; }

python3 - "$HEAD_REF" "$MANIFEST" "$WRITE_MANIFEST" "$FROM_BOM" <<'PY'
import collections, functools, json, os, re, subprocess, sys, threading, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor
from xml.etree import ElementTree

GROUP_PATH = "ee/schimke/composeai"
CENTRAL = "https://repo1.maven.org/maven2"
# Asked when Central refuses. See `central_release`.
MIRROR = "https://storage.googleapis.com/maven-central/maven2"
# Lists the version every module is published at. See `last_release`.
BOM = "rc-players-bom"

head, manifest_path, write_manifest_path = sys.argv[1], sys.argv[2], sys.argv[3]
from_bom = bool(sys.argv[4])

def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True).stdout

settings = open("settings.gradle.kts", encoding="utf-8").read()
# `\s*=\s*` rather than a literal " = ": ktfmt wraps a long assignment onto the next line, and
# `:third-party-remote-compose-player-dist` is wrapped. A regex that missed it fell back to
# deriving the directory from the project path, which does not exist on disk — and the module then
# vanished from the plan without a word.
dirs = dict(
    re.findall(r'project\("(:[^"]+)"\)\.projectDir\s*=\s*file\("([^"]+)"\)', settings)
)
paths = re.findall(r'^include\("(:[^"]+)"\)', settings, re.M)

# Paths a published module packages that neither its own directory, its project dependencies nor a
# `"../…"` literal in its build file reveal. Keyed by artifact id; repository-relative directories.
# The js-dist entry is also found by the literal scan — it is declared here as well so the input
# survives a rewrite of that build file into a form the scan cannot read.
EXTRA_INPUTS = {
    "remote-compose-player-js-dist": ["third_party/remote-compose-player"],
}

modules = {}   # artifactId -> directory
path_to_id = {}
proj_dir = {}      # project path -> directory, for EVERY included project, published or not
proj_deps = {}     # project path -> [project path], every `project(":…")` its build file names
proj_linked = {}   # project path -> {project path}, those of them that are ordinary dependencies
proj_inputs = {}   # project path -> [directory], `"../…"` paths outside its own directory
def code_only(text):
    """`text` without `//` line comments and `/* */` block comments.

    A dependency named in a comment is not a dependency: compose-preview-daemon's displayfilter
    connector quoted `api(project(":daemon:core"))` in prose, and this scan read it as an edge that
    republished the connector with every daemon-core change. `//` only counts after whitespace or at
    the start of a line, so a URL in a string survives.
    """
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"(^|\s)//[^\n]*", r"\1", text)

# The forms of a reference to a project that make it an ordinary dependency. `export` puts it in the
# Apple framework, which is a release asset and not a Maven artifact.
PLAIN_DEPENDENCY = re.compile(
    r'\b(?:(?:api|implementation)\(\s*project\("(:[^"]+)"\)\s*\)'
    r'|export\(\s*project\.dependencies\.project\("(:[^"]+)"\)\s*\))')

def linked_projects(code):
    """The projects a build file uses only as ordinary dependencies, in every place it names them."""
    plain = collections.Counter(a or b for a, b in PLAIN_DEPENDENCY.findall(code))
    named = collections.Counter(re.findall(r'"(:[^"]+)"', code))
    return {p for p, n in plain.items() if named[p] == n}

for p in paths:
    d = dirs.get(p, p.lstrip(":").replace(":", "/"))
    try:
        text = open(d + "/build.gradle.kts", encoding="utf-8").read()
    except OSError as e:
        # Never skip quietly. A module this script cannot read is a module it cannot classify, and
        # the whole point of the plan is that a wrongly-skipped publish is unrepairable — Central
        # refuses a second upload of a version. Failing here costs a red release job; guessing
        # costs a coordinate that never shipped.
        print(f"  cannot read {p}'s build file at {d}: {e}", file=sys.stderr)
        sys.exit(2)
    proj_dir[p] = d
    code = code_only(text)
    # Every `project(":…")` reference counts, not only dependency declarations: `:rc-player-wasm`
    # reaches `:rc-player-compat-tests`' outputs through `project(...).layout`, and a coarser edge
    # can only over-publish.
    proj_deps[p] = sorted(set(re.findall(r'project\("(:[^"]+)"\)', code)))
    proj_linked[p] = linked_projects(code)
    proj_inputs[p] = sorted(
        {os.path.normpath(os.path.join(d, lit)) for lit in re.findall(r'"(\.\./[^"]*)"', code)}
    )
    if 'id("composeai.maven-publishing")' not in text:
        continue
    # The artifact id is the one the module DECLARES, not the project path flattened: seven of the
    # eight agree, and `:third-party-remote-compose-player-dist` publishes as
    # `remote-compose-player-js-dist`. Reading the declaration means this script, the manifest,
    # `PublishedArtifactIds` and the POM cannot disagree about what a module is called.
    declared = re.search(r'artifactId\s*=\s*"([^"]+)"', text)
    if not declared:
        print(f"  {p}: applies composeai.maven-publishing but declares no artifactId", file=sys.stderr)
        sys.exit(2)
    aid = declared.group(1)
    modules[aid] = d
    path_to_id[p] = aid

def linked(project_path):
    """The published modules `project_path`, itself published, only links to."""
    return {d for d in proj_linked[project_path] if d in path_to_id}

def module_inputs(project_path):
    """(every directory `project_path`'s artifact can be built from, the project directories among
    them), or (None, None) if one is unresolvable.

    Walks project dependencies transitively through published and unpublished projects alike, so
    an unpublished middle module (`:rc-player-wasm`) cannot hide a change from the published module
    that packages it. It stops at the published modules this one only links to, which
    `seen_change` judges. None means "cannot tell", which the caller resolves to "publish".
    """
    aid = path_to_id[project_path]
    seen, stack, inputs = set(), [project_path], set(EXTRA_INPUTS.get(aid, ()))
    projects = set()
    while stack:
        q = stack.pop()
        if q in seen:
            continue
        seen.add(q)
        if q not in proj_dir:
            print(f"  {aid}: depends on {q}, which settings.gradle.kts does not include; "
                  "publishing", file=sys.stderr)
            return None, None
        inputs.add(proj_dir[q])
        projects.add(proj_dir[q])
        inputs.update(proj_inputs[q])
        stack.extend(d for d in proj_deps[q] if q != project_path or d not in linked(q))
    for i in inputs:
        if i == ".." or i.startswith("../") or os.path.isabs(i):
            print(f"  {aid}: input {i} is outside the repository; publishing", file=sys.stderr)
            return None, None
    return sorted(inputs), sorted(projects)

def ask(base, aid):
    """What the repository at `base` says the newest version of `aid` is: `(version, problem)`.

    `<release>` rather than `<latest>`: `latest` can name a snapshot on repositories that carry
    them, and a baseline that is not a real release would diff against a tag that does not exist.
    """
    try:
        with urllib.request.urlopen(f"{base}/{GROUP_PATH}/{aid}/maven-metadata.xml", timeout=30) as response:
            m = re.search(r"<release>([^<]+)</release>", response.read().decode("utf-8", "replace"))
        return (m.group(1), None) if m else (None, "names no release")
    except urllib.error.HTTPError as e:
        return None, f"said {e.code}"
    except Exception as e:  # noqa: BLE001 - any failure resolves to "publish"
        return None, f"did not answer ({e})"

def release_tags():
    """The version tagged at head, if any, and every release before it, newest first, as `(version, date)`."""
    number = lambda v: [int(n) for n in v.split(".")]
    at_head = git("rev-parse", f"{head}^{{commit}}").strip()
    here, earlier = None, []
    for line in git("for-each-ref", "--format=%(creatordate:unix) %(objectname) %(*objectname) %(refname:strip=2)", "refs/tags/v*").splitlines():
        date, *commits, tag = line.split()
        if not re.fullmatch(r"v\d+(\.\d+)*", tag):
            continue
        if at_head in commits:
            here = max(here or tag[1:], tag[1:], key=number)
        else:
            earlier.append((tag[1:], int(date)))
    return here, sorted((t for t in earlier if not here or number(t[0]) < number(here)), key=lambda t: number(t[0]), reverse=True)

def read_bom(version):
    """What the BOM at `version` pins, as `{artifact: version}`, or None and why it can't be read."""
    for base in (CENTRAL, MIRROR):
        try:
            with urllib.request.urlopen(f"{base}/{GROUP_PATH}/{BOM}/{version}/{BOM}-{version}.pom", timeout=30) as response:
                managed = ElementTree.fromstring(response.read()).find("{*}dependencyManagement/{*}dependencies")
            group = GROUP_PATH.replace("/", ".")
            return {d.findtext("{*}artifactId"): d.findtext("{*}version") for d in managed
                    if d.findtext("{*}groupId") == group}, None
        except urllib.error.HTTPError as e:
            problem = f"said {e.code}"
        except Exception as e:  # noqa: BLE001 - every module is looked up instead
            problem = f"did not answer ({e})"
    return None, problem

last_release_lock = threading.Lock()

@functools.lru_cache(maxsize=None)
def last_release():
    """The version of every module as of the release before head, from that release's BOM, or {}.

    A release that uploaded nothing has no BOM, so the one before it is read. The mirror runs about a
    day behind, so a BOM it lacks may still exist when the tag is under two days old: for a release
    that ends the search, and for an estimate it doesn't.
    """
    for version, date in release_tags()[1][:20]:
        pinned, problem = read_bom(version)
        if pinned:
            return {**pinned, BOM: version}
        if problem != "said 404" or (not from_bom and date > time.time() - 2 * 86400):
            print(f"  {BOM} {version} could not be read ({problem})", file=sys.stderr)
            return {}
    return {}

def central_release(aid):
    """The newest version of `aid` on Central, or None, which publishes it.

    Central rate-limits an address, which hosted runners share, and one over its limit gets 429, or
    404 for files that exist. Reading that as "never published" would upload the module for nothing,
    so Google's mirror of Central is asked next. The mirror runs about a day behind, so its answer is
    taken only when the BOM of the release before this one names the same version. Otherwise Central is
    asked again, a little later, and a module still in doubt publishes. A release always asks again
    first, since an earlier attempt at it may have uploaded this module. One that neither has, and
    that BOM doesn't name, is new.
    """
    for wait in (5, 15, 30, None):
        version, problem = ask(CENTRAL, aid)
        if version:
            return version
        version, missing = ask(MIRROR, aid)
        with last_release_lock:
            pinned = last_release().get(aid)
        releasing = release_tags()[0]
        if version and (version == releasing or (version == pinned and (wait is None or not releasing))):
            print(f"  {aid}: Central {problem}; taking {version} from Google's mirror", file=sys.stderr)
            return version
        if not pinned and problem == missing == "said 404":
            return None
        if wait is None:
            print(f"  {aid}: could not find its version (Central {problem}; Google's mirror {missing or 'has ' + version}; "
                  f"the last release's BOM {'names ' + pinned if pinned else 'does not name it'}); publishing", file=sys.stderr)
            return None
        time.sleep(wait)

def published_versions(aids):
    """The newest version on Central of each of `aids`; one that isn't there is left out.

    With `--from-bom` the last release's BOM names them all, so one request replaces one for each
    module. Only modules it doesn't name, which are new, are looked up. A release must not use it: if
    an earlier attempt failed part-way, the BOM can miss a version that is on Central, which refuses it
    a second time, or name one that never got there.
    """
    found = {aid: v for aid, v in last_release().items() if aid in aids and v} if from_bom else {}
    ask_for = sorted(set(aids) - set(found))
    # Eight at a time: Central serves these as static files.
    with ThreadPoolExecutor(max_workers=8) as pool:
        found.update((aid, v) for aid, v in zip(ask_for, pool.map(central_release, ask_for)) if v)
    if from_bom:
        print(f"  {len(aids) - len(ask_for)} versions from {BOM}, {len(ask_for)} looked up", file=sys.stderr)
    return found


if manifest_path:
    recorded = json.load(open(manifest_path, encoding="utf-8"))["modules"]
    print(f"  baseline: {manifest_path} ({len(recorded)} entries)", file=sys.stderr)
else:
    recorded = published_versions(set(modules))
    print(f"  baseline: Maven Central ({len(recorded)} of {len(modules)} coordinates)",
          file=sys.stderr)

if write_manifest_path:
    with open(write_manifest_path, "w", encoding="utf-8") as f:
        json.dump(
            {
                "_comment": "The version each coordinate is published at on Maven Central. "
                            "Resolved at release time by .github/scripts/maven-publish-plan.sh "
                            "and NOT committed - Central is the source of truth.",
                "modules": dict(sorted(recorded.items())),
            },
            f,
            indent=2,
        )
        f.write("\n")


# A shared build input can change any artifact, so it opens the gate for everything — with three
# narrowings, each of which falls back to "everything" whenever it is unsure (compose-ai-tools#5576):
#
#   a. test-only paths under build-logic/ never reach a published artifact;
#   b. an edit to a shared Kotlin file that only adds, removes or re-indents `//` comment lines and
#      blank lines leaves every artifact byte-identical;
#   c. a version-catalog change publishes the modules whose build scripts use a changed entry,
#      rather than all of them — POMs name catalog versions, so those consumers must still publish.
# Verification-only build logic: files that set up tests or register checks and change no artifact.
# Changing the first one published all 45 modules for 5.1.0, where 12 needed it. A file goes here
# only while it configures nothing that builds, compiles or publishes.
VERIFICATION_ONLY = {"gradle/robolectric-platforms.gradle.kts", "gradle/creation-isolation.gradle.kts"}
# The group every sibling repository publishes under. See "SIBLING COORDINATES" in the header.
SIBLING_GROUP = "ee.schimke.composeai"

SHARED = re.compile(r"^(build-logic/|gradle/|gradlew|settings\.gradle\.kts$|build\.gradle\.kts$)")
NOT_SHARED = re.compile(r"^build-logic/src/(test|testFixtures|functionalTest|integrationTest)/")
# What runs the build rather than what is built. See "BUILD-ONLY CHANGES" in the header.
BUILD_ONLY = re.compile(r"^(gradle/wrapper/|gradlew(\.bat)?$|build-logic/settings\.gradle\.kts$)")
# Files holding a list of modules, and what one entry looks like in each.
MODULE_TABLE_ROW = re.compile(r'^\s*"(:[^"]+)"\s+to\s+(.+?),?$', re.M)
MODULE_LISTS = {
    "settings.gradle.kts": re.compile(
        r'^(?:include\("(:[^"]+)"\)|project\("(:[^"]+)"\)\.projectDir\s*=\s*file\("([^"]+)"\))$', re.M),
    "build-logic/src/main/kotlin/ee/schimke/composeai/buildlogic/PublishedArtifactIds.kt": MODULE_TABLE_ROW,
}
SHARED_KOTLIN = re.compile(r"^(build-logic/.*\.kts?|settings\.gradle\.kts|build\.gradle\.kts)$")
CATALOG = "gradle/libs.versions.toml"

def show(rev, path):
    """`path` at `rev`, or None when it does not exist there."""
    r = subprocess.run(["git", "show", f"{rev}:{path}"], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None

def code_lines(text):
    """The lines of a Kotlin file with blank lines, `//` comment lines and indentation dropped."""
    return [s for s in (line.strip() for line in text.splitlines()) if s and not s.startswith("//")]

def comment_only(tag, path):
    """Did `path` change between `tag` and head in whole-line `//` comments and whitespace only?

    Deliberately narrow. A trailing `// comment` after code, a `/* block */` comment and anything
    else count as a real change. A raw string (`\"\"\"`) is the one place a line starting with `//`
    is not a comment, so a file containing one is never judged comment-only.
    """
    old, new = show(tag, path), show(head, path)
    if old is None or new is None or '"""' in old or '"""' in new:
        return False
    return code_lines(old) == code_lines(new)

def only_adds_modules(tag, path):
    """Did `path` change between `tag` and head only by listing more modules (and in comments)?

    Every entry the file had must still be there unchanged: a moved directory or a renamed artifact
    is a real change. So is any other line.
    """
    entry = MODULE_LISTS.get(path)
    old, new = show(tag, path), show(head, path)
    if entry is None or old is None or new is None or '"""' in old or '"""' in new:
        return False
    old, new = "\n".join(code_lines(old)), "\n".join(code_lines(new))
    had, has = set(entry.findall(old)), set(entry.findall(new))
    # The project path is the first field starting with ":". A new line about a project already
    # listed, such as a `projectDir` for one that used its default directory, is not a new module.
    listed = lambda rows: {next(x for x in row if x.startswith(":")) for row in rows}
    if not had <= has or listed(has - had) & listed(had):
        return False
    return code_lines(entry.sub("", old)) == code_lines(entry.sub("", new))

# Test wiring in shared build logic: which framework runs the tests and what is on their classpath.
# It is compared with the lines between these two markers left out, wherever a build file has them.
TEST_ONLY_BEGIN = "// test-only: begin"
TEST_ONLY_END = "// test-only: end"
# A region naming any of these can reach an artifact or a POM, whatever its markers say, so it counts.
SHIPPED = re.compile(
    r'"(api|implementation|compileOnly|compileOnlyApi|runtimeOnly)"'
    r"|\b(api|implementation|compileOnly|compileOnlyApi|runtimeOnly)\s*\("
    r"|[mM]ain(Api|Implementation|CompileOnly|RuntimeOnly)\b"
    r"|testFixtures|compilerOptions|KotlinCompil|JavaCompile|sourceSets|[pP]ublishing\b|[pP]ublication|\bJar\b")
# build-logic's own dependencies are the build's class path, not a module's. A test framework's
# Gradle plugin may be marked there; anything else still counts.
BUILD_LOGIC_SCRIPT = "build-logic/build.gradle.kts"
TEST_FRAMEWORK_PLUGIN = re.compile(r'\bimplementation\s*\(\s*"(de\.infix\.testBalloon|org\.junit[\w.]*):')
# Lines that are test wiring without a marker, and the imports it needs. The TestBalloon plugin
# applies its compiler plugin to test source sets only and brings no dependency of its own; the
# `…-conventions` are this family's test-framework plugins.
TEST_ONLY_LINE = re.compile(
    r"^((project\.)?tasks\.withType<Test>\(\)\.configureEach \{ useJUnit(Platform)?\(\) \}"
    r"|useJUnit(Platform)?\(\)"
    r"|alias\(libs\.plugins\.testballoon\)( apply false)?"
    r'|id\("composeai\.(junit|testballoon)-conventions"\)'
    r"|(test(?!Fixtures)|[a-z]\w*Test)\w*(Implementation|CompileOnly|RuntimeOnly)\((?:[^()]|\([^()]*\))*\)"
    r"|import org\.gradle\.(api\.tasks\.testing\.Test|api\.artifacts\.VersionCatalogsExtension|kotlin\.dsl\.\w+))$")

# `plugins { x }` on one line is the same script as `plugins {`, `x` and `}` on three, which is how
# the formatter writes it once a second entry, such as a test framework's plugin, joins the block.
ONE_LINE_BLOCK = re.compile(r"^(plugins|dependencies) \{ ([^{};]+) \}$")

def open_block(line):
    """`line` as the formatter would write it if its block held more than one entry."""
    block = ONE_LINE_BLOCK.match(line)
    return [f"{block[1]} {{", block[2], "}"] if block else [line]

def multiline_raw_string(text):
    """Does `text` hold a raw string spanning lines, where a line starting `//` is not a comment?"""
    return any(line.count('"""') % 2 for line in text.splitlines())

def segments(text, path):
    """The code lines of `text` that can reach an artifact, with each test-only region as one tuple.

    No comments and no TEST_ONLY_LINE. When any region is in doubt, none is one: its lines count.
    """
    def code(lines):
        opened = (l for line in code_lines("\n".join(lines)) for l in open_block(line))
        return [l for l in opened if not TEST_ONLY_LINE.match(l)]

    plain = code(text.splitlines())
    if multiline_raw_string(text):
        return plain
    out, outside, region = [], [], None
    for line in text.splitlines():
        line = line.strip()
        if line == TEST_ONLY_BEGIN:
            if region is not None:
                return plain
            out += code(outside)
            outside, region = [], []
        elif line == TEST_ONLY_END:
            if region is None:
                return plain
            joined = "\n".join(code_lines("\n".join(region)))
            shipped = TEST_FRAMEWORK_PLUGIN.sub("", joined) if path == BUILD_LOGIC_SCRIPT else joined
            if SHIPPED.search(shipped) or any(joined.count(a) != joined.count(b) for a, b in ("{}", "()")):
                return plain
            if code(region):
                out.append(tuple(code(region)))
            region = None
        else:
            (outside if region is None else region).append(line)
    return plain if region is not None else out + code(outside)

def shipped_code(text, path):
    """`text` without its test wiring, or unchanged when a line of it may not be what it looks like."""
    if multiline_raw_string(text):
        return text
    return "\n".join(s for s in segments(text, path) if isinstance(s, str))

def same_but_regions(old, new):
    """Are two `segments` lists the same once their regions are left out?

    A region at one side also covers the same lines unmarked at the other, but only in the same
    place, so marking wiring that was already there is no change. The same lines anywhere else
    may be a shipped use of them, and count.
    """
    i = j = 0
    while i < len(old) or j < len(new):
        a, b = old[i] if i < len(old) else None, new[j] if j < len(new) else None
        if isinstance(a, tuple) and isinstance(b, tuple):
            i, j = i + 1, j + 1
        elif isinstance(b, tuple):
            i, j = i + (len(b) if tuple(old[i:i + len(b)]) == b else 0), j + 1
        elif isinstance(a, tuple):
            i, j = i + 1, j + (len(a) if tuple(new[j:j + len(a)]) == a else 0)
        elif a == b:
            i, j = i + 1, j + 1
        else:
            return False
    return True

def test_wiring_only(tag, path):
    """Did `path` change between `tag` and head only in test wiring (and comments)?

    A file that does not exist at one revision is compared as an empty one.
    """
    old, new = show(tag, path) or "", show(head, path) or ""
    if multiline_raw_string(old) or multiline_raw_string(new):
        return False
    return same_but_regions(segments(old, path), segments(new, path))

def module_script(path):
    """Is `path` a module's own build script, and not a template it packages?"""
    return os.path.basename(path) == "build.gradle.kts" and "/src/" not in path

def load_catalog(rev):
    raw = show(rev, CATALOG)
    if raw is None:
        return None
    try:
        import tomllib
        data = tomllib.loads(raw)
    except Exception:  # noqa: BLE001 - no tomllib, or a catalog it cannot read: publish everything
        return None
    if set(data) - {"versions", "libraries", "plugins", "bundles"}:
        return None
    if not all(isinstance(v, dict) for v in data.values()):
        return None
    return data

def version_ref(entry):
    if isinstance(entry, dict) and isinstance(entry.get("version"), dict):
        return entry["version"].get("ref")
    return None

def catalog_changes(tag):
    """Every catalog entry that moved between `tag` and head, or None when that is not certain.

    Returned as accessor paths below `libs.`: `foo-bar`, `plugins.foo`, `bundles.foo`,
    `versions.foo`. A changed version ref moves every library and plugin that uses it; a changed
    library moves every bundle that contains it.
    """
    old, new = load_catalog(tag), load_catalog(head)
    if old is None or new is None:
        return None
    ov, nv = old.get("versions", {}), new.get("versions", {})
    refs = {k for k in set(ov) | set(nv) if ov.get(k) != nv.get(k)}
    changed = {f"versions.{k}" for k in refs}
    moved_libs = set()
    for section, prefix in (("libraries", ""), ("plugins", "plugins.")):
        o, n = old.get(section, {}), new.get(section, {})
        for k in set(o) | set(n):
            if o.get(k) != n.get(k) or version_ref(o.get(k)) in refs or version_ref(n.get(k)) in refs:
                changed.add(prefix + k)
                if section == "libraries":
                    moved_libs.add(k)
    o, n = old.get("bundles", {}), new.get("bundles", {})
    for k in set(o) | set(n):
        if o.get(k) != n.get(k) or set(o.get(k) or ()) & moved_libs or set(n.get(k) or ()) & moved_libs:
            changed.add(f"bundles.{k}")
    return changed - sibling_entries(old, new) - formatter_entries(old, new)


def formatter_entries(old, new):
    """The catalog's ktfmt plugin, and its version unless something else shares it."""
    entries, refs = set(), collections.defaultdict(list)
    for cat in (old, new):
        for section, prefix in (("libraries", ""), ("plugins", "plugins.")):
            for k, e in cat.get(section, {}).items():
                ours = section == "plugins" and isinstance(e, dict) and e.get("id") == "com.ncorti.ktfmt.gradle"
                if ours:
                    entries.add(prefix + k)
                if version_ref(e):
                    refs[version_ref(e)].append(ours)
    return entries | {f"versions.{r}" for r, ours in refs.items() if all(ours)}


def sibling_entries(old, new):
    """Catalog entries that only ever name a sibling coordinate. See "SIBLING COORDINATES".

    A library or plugin is a sibling when its coordinate is in SIBLING_GROUP at both revisions; a
    version is one when every library and plugin that refers to it, at both revisions, is, AND no
    build script reads it as a value (`libs.versions.foo`, `findVersion("foo")`). A version read as
    a value can be baked into an artifact -- compose-ai-tools' Gradle plugin embeds the daemon
    version it launches -- so it stays an input. A version also used by anything else stays an
    input, and so does a bundle.
    """
    def coordinate(section, entry):
        if isinstance(entry, str):
            return entry
        if not isinstance(entry, dict):
            return ""
        if section == "plugins":
            return entry.get("id", "")
        return entry.get("module") or f"{entry.get('group', '')}:{entry.get('name', '')}"

    def is_sibling(section, entry):
        c = coordinate(section, entry)
        return c.startswith(SIBLING_GROUP + ":") or (section == "plugins" and c.startswith(SIBLING_GROUP + "."))

    out = set()
    refs = collections.defaultdict(list)
    for cat in (old, new):
        for section, prefix in (("libraries", ""), ("plugins", "plugins.")):
            for k, e in cat.get(section, {}).items():
                sib = is_sibling(section, e)
                r = version_ref(e)
                if r:
                    refs[r].append(sib)
                if sib:
                    out.add(prefix + k)
    for section, prefix in (("libraries", ""), ("plugins", "plugins.")):
        for k in set(old.get(section, {})) | set(new.get(section, {})):
            if prefix + k in out and not all(
                is_sibling(section, cat.get(section, {}).get(k)) for cat in (old, new) if k in cat.get(section, {})
            ):
                out.discard(prefix + k)
    out |= {f"versions.{r}" for r, sibs in refs.items() if sibs and all(sibs) and not read_as_value(r)}
    return out


def read_as_value(version):
    """Does any build script read catalog version `version` itself, rather than through a library?"""
    dotted = re.sub(r"[-_.]", ".", version)
    accessor = re.compile(r"\blibs\.versions\." + re.escape(dotted) + r"(?![A-Za-z0-9_])", re.I)
    by_name = re.compile(r'findVersion\(\s*"' + r"[-_.]".join(map(re.escape, re.split(r"[-_.]", version))) + '"', re.I)
    for root, dirnames, names in os.walk("."):
        dirnames[:] = [d for d in dirnames if d not in ("build", ".gradle", ".git", "node_modules")]
        for n in names:
            if n.endswith(".gradle.kts") or (n.endswith(".kt") and "build-logic" in root):
                text = normalise_script(read(os.path.join(root, n)))
                if accessor.search(text) or by_name.search(text):
                    return True
    return False

def accessor_name(entry):
    """`entry` as its generated accessor spells it: `foo-bar` and `foo_bar` are both `foo.bar`."""
    return re.sub(r"[-_.]", ".", entry).lower()

def accessor_names(catalog):
    """The accessor of every entry of a loaded catalog, prefixed as `catalog_changes` names them."""
    prefixes = {"versions": "versions.", "libraries": "", "plugins": "plugins.", "bundles": "bundles."}
    return {accessor_name(prefix + k) for section, prefix in prefixes.items() for k in catalog.get(section, {})}

def reference_patterns(entries, accessors):
    """Regexes that find a use of any of `entries` in a build script.

    Both the generated accessor (`libs.foo.bar`, with `-` and `_` mapped to `.` as Gradle does) and
    the alias as a string (`findLibrary("foo-bar")`, `findVersion("foo")`). Case-insensitive, and a
    longer alias sharing a prefix also matches: both only ever over-publish.

    Accessors are looked for only for those in `accessors`, the ones the catalog has at both ends
    (by accessor, so an alias renamed from `foo-bar` to `foo_bar` still counts). A
    script can't have used one that was not there, so one that uses a new entry has itself changed.
    Otherwise a new `foo` would match every old use of `foo-bar`.
    """
    pats = []
    for e in sorted(entries):
        dotted = accessor_name(e)
        if dotted in accessors:
            pats.append(re.compile(r"\blibs\." + re.escape(dotted) + r"(?![A-Za-z0-9_])", re.I))
        name = e.split(".", 1)[1] if e.split(".", 1)[0] in ("versions", "plugins", "bundles") else e
        pats.append(re.compile('"' + r"[-_.]".join(map(re.escape, re.split(r"[-_.]", name))) + '"', re.I))
    return pats

def normalise_script(text):
    # ktfmt may break an accessor chain across lines; `libs\n  .foo` is `libs.foo`.
    return re.sub(r"\s*\.\s*", ".", text)

def references(text, pats):
    text = normalise_script(text)
    return next((p.pattern for p in pats if p.search(text)), None)

def read(path):
    try:
        return open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""

def shared_catalog_use(pats):
    """The shared build file that uses a changed catalog entry, if any. That entry can reach every
    module (a convention plugin's dependency, a plugin on the root classpath), so it publishes all."""
    files = ["settings.gradle.kts", "build.gradle.kts"]
    for root, dirnames, names in os.walk("build-logic"):
        dirnames[:] = [d for d in dirnames if d not in ("build", ".gradle")]
        files += [os.path.join(root, n) for n in names if n.endswith((".kt", ".kts"))]
    for f in files:
        if NOT_SHARED.match(f):
            continue
        text = read(f)
        if f == "settings.gradle.kts":
            # `version("compose-remote", "1.0.0-SNAPSHOT")` in a catalog builder OVERRIDES that
            # entry (snapshot mode only); it is a write, not a use of the catalog's value.
            text = re.sub(r'\bversion\(\s*"[^"]*"\s*,', "version(", text)
        hit = references(shipped_code(text, f), pats)
        if hit:
            return f"{f} ({hit})"
    return None

script_cache = {}
def module_scripts(directory):
    if directory not in script_cache:
        texts = []
        for root, dirnames, names in os.walk(directory):
            dirnames[:] = [d for d in dirnames if d not in ("build", ".gradle", "node_modules")]
            for n in names:
                if n.endswith(".gradle.kts"):
                    path = os.path.join(root, n)
                    texts.append(shipped_code(read(path), path))
        script_cache[directory] = "\n".join(texts)
    return script_cache[directory]

def uses_catalog_change(directory, pats):
    text = module_scripts(directory)
    # A script that reads a TOML file itself (a path in a string literal) is outside what the
    # accessor scan can see. A mention in a comment is not a read, and would dirty every catalog
    # change for no reason.
    return re.search(r'\.toml"', text) is not None or references(text, pats) is not None

def shared_verdict(tag, files):
    """(publish everything?, catalog patterns to test each module against)."""
    pats = None
    for f in files:
        if not SHARED.match(f):
            continue
        if NOT_SHARED.match(f):
            print(f"  {tag}: {f} is test-only; not a shared input", file=sys.stderr)
            continue
        if f in VERIFICATION_ONLY:
            print(f"  {tag}: {f} is verification-only; not a shared input", file=sys.stderr)
            continue
        if f == CATALOG:
            changes = catalog_changes(tag)
            if changes is None:
                print(f"  {tag}: could not diff {CATALOG}; publishing every module", file=sys.stderr)
                return True, None
            print(f"  {tag}: catalog entries changed: {', '.join(sorted(changes)) or '<none>'}",
                  file=sys.stderr)
            pats = reference_patterns(changes, accessor_names(load_catalog(tag)) & accessor_names(load_catalog(head)))
            hit = shared_catalog_use(pats) if pats else None
            if hit:
                print(f"  {tag}: a changed catalog entry is used by {hit}; publishing every module",
                      file=sys.stderr)
                return True, None
            continue
        if BUILD_ONLY.match(f):
            print(f"  {tag}: {f} is build-only; not a shared input", file=sys.stderr)
            continue
        if SHARED_KOTLIN.match(f) and comment_only(tag, f):
            print(f"  {tag}: {f} changed only in comments or whitespace", file=sys.stderr)
            continue
        if SHARED_KOTLIN.match(f) and test_wiring_only(tag, f):
            print(f"  {tag}: {f} changed only in test wiring; not a shared input", file=sys.stderr)
            continue
        if only_adds_modules(tag, f):
            print(f"  {tag}: {f} only lists new modules; not a shared input", file=sys.stderr)
            continue
        print(f"  {tag}: shared build input {f} changed", file=sys.stderr)
        return True, None
    return False, pats

# A test source set of a Gradle project, matched against a path RELATIVE TO THAT PROJECT'S
# DIRECTORY: `src/test`, `src/functionalTest`, and the KMP `src/commonTest`, `src/jvmTest`,
# `src/iosTest`, `src/wasmJsTest`, `src/androidHostTest`… No artifact carries one, so a change that
# touches only these publishes nothing. Every `…Main` source set is published and never matches.
# `src/testFixtures` IS published (`java-test-fixtures` adds it as a variant), so it still counts.
#
# Anchored at a project directory on purpose. A `"../…"` literal or an EXTRA_INPUTS path is a
# directory a module packages wholesale (`srcDir("../vendored/src")` compiles `vendored/src/test`
# into MAIN), so nothing under one is ever filtered — only a project's own source sets are.
TEST_SOURCE = re.compile(r"^src/(?!testFixtures/)(test[A-Za-z0-9]*|[a-z][A-Za-z0-9]*Test[A-Za-z0-9]*)/")

def test_source(path, projects):
    """Is `path` inside a test source set of one of the project directories `projects`?"""
    return any(path.startswith(d + "/") and TEST_SOURCE.match(path[len(d) + 1:]) for d in projects)

@functools.lru_cache(maxsize=None)
def shipped_changes(tag, inputs, projects):
    """(files changed under `inputs` between `tag` and head, those of them that can reach an artifact)."""
    # `:(top)` anchors each pathspec at the repository root whatever the working directory.
    # `--no-renames`: a main file moved into a test source set must still show as a deletion from
    # main, not only as an addition the test filter would then drop.
    out = git("diff", "--no-renames", "--name-only", f"{tag}..{head}", "--",
              *(f":(top){i}" for i in inputs))
    changed = [f for f in out.split("\n") if f]
    shipped = [f for f in changed if not test_source(f, projects)]
    return changed, [f for f in shipped if not (module_script(f) and test_wiring_only(tag, f))]

# Source sets whose public API the klib dump records in full.
KLIB_SOURCE = re.compile(
    r"^src/(common|nonAndroid|skiko|skikoNative|native|apple|ios|macos|linux|wasmJs)Main/.*\.kt$")
# Files no dependent holds anything of: a profile ships in the AAR of the module it was made for.
OWN_FILE = re.compile(r"(\.md$|/src/androidMain/generated/baselineProfiles/)")
API_DUMP = re.compile(r"^api/.*\.api$")

TYPE = re.compile(r"\b(class|interface|object)\b[^(]*\{")

def dump_entries(text):
    """The lines of an API dump, each with the lines it is nested in and any `// Targets` above it."""
    out, stack, targets = [], [], ""
    for line in text.splitlines():
        entry, indent = line.strip(), len(line) - len(line.lstrip())
        if not entry or entry == "}":
            continue
        if entry.startswith("// Targets"):
            targets = entry
            continue
        while stack and stack[-1][0] >= indent:
            stack.pop()
        parents = tuple(e for _, e in stack)
        out.append((parents, targets + entry))
        stack.append((indent, targets + entry))
        targets = ""
    return out

# A function's name in the klib dump, from the signature at the end of its line.
KLIB_FUNCTION = re.compile(r"\bfun\b.* // .*\|([\w<>-]+)[@#(]|\bconstructor\b.* // .*\|(<init>)[@#(]")

def function_name(parents, entry):
    """What an overload shares with `entry`: its name, and for a constructor its class. None for an accessor."""
    m = KLIB_FUNCTION.search(entry)
    name = m and (m[1] or m[2])
    if not name or name.startswith(("<get-", "<set-")):
        return None
    return (name, parents) if name == "<init>" else name

def only_grew(old, new):
    """Can a module built against the API dump `old` link to `new`, and mean the same by it?"""
    if old is None or new is None:
        return False
    had, has = collections.Counter(dump_entries(old)), collections.Counter(dump_entries(new))
    if had - has:
        return False
    named = {function_name(p, e) for p, e in had} - {None}
    existing = {e for parents, entry in had for e in (*parents, entry)}
    for parents, entry in has - had:
        # A new type, or part of one, is in no artifact yet. Only what joins an existing type counts.
        if not existing.issuperset(parents) or TYPE.search(entry):
            continue
        owner = next((p for p in reversed(parents) if TYPE.search(p)), "")
        if re.search(r"\binterface\b", owner) or (owner and re.search(r"\babstract\b", entry)):
            return False
        # An overload can take over a call, in an inline body or in the dependent itself, once rebuilt.
        if function_name(parents, entry) in named:
            return False
    return True
# Declarations whose content can be compiled into a dependent.
COPIED = re.compile(r"\b(inline|const|typealias)\b")

HIDDEN = re.compile(r"^(?:@\w+(?:\([^()]*\))? )*(?:private|internal)\b")

def without_comment_lines(text):
    """`text` without the comments that have their lines to themselves.

    One after code stays, and counts as code: telling it from `"//"` in a string needs a parser.
    """
    text = re.sub(r"^[ \t]*/\*.*?\*/[ \t]*$", "", text, flags=re.S | re.M)
    return re.sub(r"^[ \t]*//.*$", "", text, flags=re.M)

# Functions the language calls for an operator, a delegate, a loop or a destructuring, unnamed.
UNNAMED_CALL = re.compile(
    r"(getValue|setValue|provideDelegate|get|set|invoke|iterator|next|hasNext|component\d+|contains|compareTo"
    r"|equals|rangeTo|rangeUntil|not|inc|dec|unaryPlus|unaryMinus|(plus|minus|times|div|rem)(Assign)?)$")

def imports_matter(old, new, declarations):
    """Did an import change that can alter what a name in `declarations` means, or go unnamed there?"""
    lines = lambda text: set(re.findall(r"^import (.+)$", text or "", re.M))
    for line in lines(old) ^ lines(new):
        name = re.search(r"([\w*]+)`?\s*$", line)
        if not name or name[1] == "*" or UNNAMED_CALL.match(name[1].strip()):
            return True
        if any(re.search(rf"\b{re.escape(name[1])}\b", d) for d in declarations):
            return True
    return False

def copied_declarations(text):
    """`(declarations, private ones)`: every inline, const and typealias declaration in `text`, whole.

    A declaration runs to the next line indented no deeper than its first, past the lines that close
    its brackets, which is how the formatter writes one. Comment lines are left out. A file with a raw
    string, whose lines can be indented anyhow, counts as a whole when it has any. Private and
    internal ones can't be copied into another module, but a public constant may be made from one.
    """
    if text is None:
        return collections.Counter(), collections.Counter()
    if '"""' in text:
        return collections.Counter([text] if COPIED.search(text) else []), collections.Counter()
    lines = [l.rstrip() for l in without_comment_lines(text).splitlines() if l.strip()]
    indent = lambda l: len(l) - len(l.lstrip())
    public, private = collections.Counter(), collections.Counter()
    for i, line in enumerate(lines):
        if not COPIED.search(line):
            continue
        # What it is declared in, so that two of one name in different objects are not taken for each other.
        owners, level = [], indent(line)
        for above in reversed(lines[:i]):
            if indent(above) < level or (indent(above) == level and owners and owners[-1][0] in ")}]"):
                owners.append(above.strip())
                level = indent(above)
            if level == 0 and owners and owners[-1][0] not in ")}]":
                break
        end = i + 1
        while end < len(lines) and (indent(lines[end]) > indent(line) or lines[end].lstrip()[0] in ")}]"):
            end += 1
        hidden = HIDDEN.match(line.strip()) and "PublishedApi" not in text
        (private if hidden else public)["\n".join([*(f"in {o}" for o in owners), *(l.strip() for l in lines[i:end])])] += 1
    return public, private

@functools.lru_cache(maxsize=None)
def all_copied(directory):
    """Every declaration at head, public or not, that `copied_declarations` finds in a project."""
    files = git("ls-tree", "-r", "--name-only", "--full-tree", head, "--", f"{directory}/").splitlines()
    return [d for f in files if f.endswith(".kt") and not test_source(f, [directory])
            for part in copied_declarations(show(head, f)) for d in part]

def copies_changed(directory, old, new):
    """Did a declaration that a dependent may hold a copy of change or go, between two texts of a file?

    New ones are in no artifact yet. A changed import counts when a declaration may use it. A changed private constant counts when any declaration names it.
    """
    (old_public, old_private), (new_public, new_private) = copied_declarations(old), copied_declarations(new)
    # Private constants too: a public one in any file may be made from them.
    use_imports = [*old_public, *(d for d in old_private if re.search(r"\bconst\b", d))]
    if old_public - new_public or (use_imports and imports_matter(old, new, use_imports)):
        return True
    for gone in old_private - new_private:
        name = re.search(r"\bconst\s+val\s+(\w+)", gone)
        if name and any(re.search(rf"\b{name[1]}\b", d) and not re.search(rf"\bconst\s+val\s+{name[1]}\b", d)
                        for d in all_copied(directory)):
            return True
    return False

@functools.lru_cache(maxsize=None)
def seen_change(project_path, tag):
    """What changed in this published module since `tag` that a module linking to it can see, or None."""
    directory = proj_dir[project_path]
    inputs, projects = module_inputs(project_path)
    if inputs is None:
        return "its inputs are not known"
    changed = [f for f in shipped_changes(tag, tuple(inputs), tuple(projects))[1] if not OWN_FILE.search(f)]
    # The dumps are compared by CI with what the module builds, so they are the API at both ends.
    for rev in (tag, head) if changed else ():
        if ".klib.api" not in git("ls-tree", "-r", "--name-only", "--full-tree", rev, "--", f"{directory}/api/"):
            return "it has no klib API dump"
    for f in changed:
        inside = f[len(directory) + 1:] if f.startswith(directory + "/") else ""
        if API_DUMP.match(inside):
            if not only_grew(show(tag, f), show(head, f)):
                return f
            continue
        if not KLIB_SOURCE.match(inside):
            return f
        if copies_changed(directory, show(tag, f), show(head, f)):
            return f"inline, const or typealias in {f}"
    if catalog_pats.get(tag[1:]) and any(uses_catalog_change(i, catalog_pats[tag[1:]]) for i in inputs):
        return "a changed catalog entry"
    return None

def seen_below(project_path, tag):
    """The first change since `tag` that `project_path` can see in the modules it links to, or None."""
    stack, seen = [project_path], set()
    while stack:
        for d in sorted(linked(stack.pop()) - seen):
            seen.add(d)
            why = seen_change(d, tag)
            if why:
                return f"{path_to_id[d]} ({why})"
            stack.append(d)
    return None

def changed_since(aid, version, inputs, projects):
    """Did anything published from `inputs` move between the tag for `version` and head?"""
    tag = f"v{version}"
    if subprocess.run(["git", "rev-parse", "--verify", "-q", tag + "^{commit}"],
                      capture_output=True).returncode != 0:
        print(f"  {aid}: no tag {tag}; publishing", file=sys.stderr)
        return True
    changed, shipped = shipped_changes(tag, tuple(inputs), tuple(projects))
    if changed and not shipped:
        print(f"  {aid}: only tests and their wiring changed since {tag}", file=sys.stderr)
    return bool(shipped)

shared_changed = False
catalog_pats = {}  # baseline version -> patterns for the catalog entries changed since it
for version in sorted(set(recorded.values())):
    tag = f"v{version}"
    if subprocess.run(["git", "rev-parse", "--verify", "-q", tag + "^{commit}"],
                      capture_output=True).returncode != 0:
        shared_changed = True
        break
    files = [f for f in git("diff", "--no-renames", "--name-only", f"{tag}..{head}").split("\n") if f]
    shared_changed, pats = shared_verdict(tag, files)
    if shared_changed:
        break
    if pats:
        catalog_pats[version] = pats

if shared_changed:
    print("  a shared build input changed; publishing every module", file=sys.stderr)
    for aid in sorted(modules):
        print(aid)
    sys.exit(0)

dirty = set()
for p, aid in path_to_id.items():
    if aid not in recorded:
        print(f"  {aid}: never published; publishing", file=sys.stderr)
        dirty.add(aid)
        continue
    inputs, projects = module_inputs(p)
    if inputs is None or changed_since(aid, recorded[aid], inputs, projects):
        dirty.add(aid)
    elif recorded[aid] in catalog_pats and any(
        uses_catalog_change(i, catalog_pats[recorded[aid]]) for i in inputs
    ):
        # Every input directory, not only the module's own: an unpublished project it packages
        # can be the one naming the changed entry.
        print(f"  {aid}: uses a changed catalog entry; publishing", file=sys.stderr)
        dirty.add(aid)

# Rule 2, for the modules it can still skip: a linked dependency changed in a way they can see. A
# module with no baseline tag is dirty already.
for p, aid in path_to_id.items():
    if aid not in dirty and (why := seen_below(p, f"v{recorded[aid]}")):
        print(f"  {aid}: built from what changed in {why}; publishing", file=sys.stderr)
        dirty.add(aid)

# A module that uses a published one any other way publishes whenever that one does.
rev = collections.defaultdict(set)
for p, aid in path_to_id.items():
    for d in proj_deps[p]:
        if d in path_to_id and d not in linked(p):
            rev[path_to_id[d]].add(aid)
stack = list(dirty)
while stack:
    m = stack.pop()
    for r in rev.get(m, ()):
        if r not in dirty:
            dirty.add(r)
            stack.append(r)

print(f"  {len(dirty)} of {len(modules)} modules publish", file=sys.stderr)
for aid in sorted(dirty):
    print(aid)
PY
