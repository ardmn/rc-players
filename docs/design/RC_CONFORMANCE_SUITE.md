# The conformance corpus as a TestBalloon suite

Scores a Remote Compose player against AndroidX's conformance corpus, in this repository or any other.
The library is young: expect its API to change while the corpus is unmerged upstream.

```kotlin
dependencies {
  testImplementation(platform("ee.schimke.composeai:rc-players-bom:<version>"))
  testImplementation("ee.schimke.composeai:rc-conformance-testballoon")
  testRuntimeOnly("ee.schimke.composeai:rc-conformance-corpus")
}
```

```kotlin
val MyPlayerConformance by
  rcConformanceSuite(
    corpus = RcCorpus.classpath(),
    record = File("conformance"),
  ) {
    MyPlayerEngine()
  }
```

## Upstream's files are the tests

AndroidX maintains the golds. We keep them on the vendor branch exactly as upstream writes them, and
the suite reads those files when tests are discovered. Nothing is generated, converted or annotated,
so updating is `refresh.sh` on the vendor branch and a run.

The tree follows the files: category, gold, then one test per check, plus `plays` for a document that
throws. That is 413 golds and 5,436 checks.

```
RcPlayerConformance
  layout
    column_basic
      plays
      initial tree
      resize_1 tree
```

A gold is played once, in a fixture, when its first test starts. The checks read what that playback
saw. Whatever we have to say about a gold lives in our own files, never in upstream's.

## The record

`rc-conformance/record/<player>/` holds two files, both written by the suite:

- `known-failures.txt`: the failing checks of each gold.
- `corpus.lock`: the hash of each gold when it was recorded.

A recorded failure is reported as skipped. A new failure fails, and so does a recorded one that now
passes, so the record can't go stale. The lock tells the two causes apart: a failure says whether
upstream added or changed that gold since the record. With neither, the player changed.

| `-Prc.onChange=` | A check that differs from the record |
| --- | --- |
| `report` (default here) | is skipped, so the nightly run stays a measurement |
| `fail` (the library's default) | fails its test |
| `record` | is written to the record |

### Accepted differences and pushback

A reason after `#` says why a failure is allowed to stand, for a whole gold or for one check:

```
lean_box  # accepted: Layout is in whole pixels
  initial tree
expr_integer_bitwise_ops
  initial float 101  # disputed: the document has no expressions
  initial float 102
```

- `accepted:` the gold is right about AndroidX, and the player differs on purpose.
- `disputed:` we think the gold is wrong. [The dispute log](RC_CONFORMANCE_PUSHBACK.md) has the evidence.
- Anything else, or nothing, is a gap in the player.

Each skipped test shows its reason, and the scorecard counts the three kinds. The score still counts
all of them as failures. Reasons survive `record`, but don't spread: a new failure in a gold that has
a reason is written as `unexplained` until someone says why.

Checked by recording against the September corpus (364 golds) and gating on December's (413). All 257
new failures were in golds upstream had added, all 39 new passes were in golds it had changed, and
none was put down to the player.

## Updating the corpus

1. Refresh the vendor branch from Gerrit.
2. Run with `-Prc.onChange=fail`. The failures are the upstream changes, each labelled as such.
3. Run with `-Prc.onChange=record`, add reasons, and commit the record's diff.
4. Set the new commit in `corpus.properties`, so the next release publishes it.

## Running part of it

`-Prc.filter=layout` works on the `conformance` task. A project with an ordinary `test` task can pick
one check, with `*` between the levels:

```bash
./gradlew test --tests '*MyPlayerConformance*column_basic*resize_1 tree'
```

## The pieces

| Module | Contents | Depends on |
| --- | --- | --- |
| `:rc-conformance-runner` | Formats, timeline loop, comparators, record, reports | kotlinx.serialization. No player, no test framework. |
| `:rc-conformance-testballoon` | `rcConformanceSuite` | The runner and TestBalloon |
| `:rc-conformance-corpus` | Upstream's golds and font, byte for byte, in a jar | Nothing |
| `:rc-conformance` | This repository's three player adapters | The first two |

The first three are published with the players and are in the BOM. `RcCorpus + RcCorpus` adds a
project's own golds in the same format, for behaviour upstream doesn't cover.

The corpus jar is packed from git at the commit in
[`corpus.properties`](../../rc-conformance/corpus/corpus.properties), never from a checkout, so a
release publishes the corpus that was reviewed. A release publishes it again only when that file
changes.

## What a separate project needed

A standalone build ran AndroidX's own `remote-core` 1.0.0-alpha26 from those jars. The suite was about
ten lines and the adapter about 190. 296 of 413 golds passed. **That number measures a quick adapter,
not AndroidX**: it draws nothing and leaves out several step kinds and probes.

It also showed that `concurrent = true` is only safe for an engine whose documents share nothing.
`remote-core` shares a `Calendar`, so playing in parallel broke 38 golds and changed from run to run.
The default is one gold at a time. The CMP lane plays in parallel, with the same results.

## Limits

- The upstream change (Gerrit 4302372) is unmerged, so check names can still move.
- The runner is JVM only: it uses `java.io.File` and ImageIO. A player on iOS, Wasm or an Android
  device needs a worker process, as the Swift and GPUI lanes have.
- TestBalloon is tied to a Kotlin version, so a consumer needs the TestBalloon and Kotlin versions the
  suite was built with. The runner doesn't have that problem.
