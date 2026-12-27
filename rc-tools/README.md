# rc-tools

Small command line tools for Remote Compose documents (`.rc`) and streams (`.rcrec`), after the
Unix tools that do the same for text. Each does one thing, reads standard input when it is given no
file, writes to standard output, and says with its exit status how it went, so they work in pipes
and scripts, with each other and with the tools already there.

They are one native program with no JVM to start: `rccat` on a document takes a few milliseconds.
It is a sample of what `rc-player-edit` and `rc-player-edit-stream` can do in Kotlin/Native, and is
not published.

```sh
rc-tools/install.sh              # builds it, and links each tool's name into ~/.local/bin
rccat --help                     # what each takes
rc-tools/demos/rccat.sh          # a demo of each, by its name; run-all.sh runs them all
```

## The tools

Each has a [demo](demos), a script that shows its use case with real documents, printing each
command before it runs it.

| Tool | Like | For |
| --- | --- | --- |
| [`rccat`](demos/rccat.sh) | `cat`, `objdump`, `tcpdump` | What is in this binary? What is a live card sent, how often, and what does that save? |
| [`rcinfo`](demos/rcinfo.sh) | `file`, `readelf` | Which values can an app set, which taps is it told of, and where does the card play? |
| [`rclint`](demos/rclint.sh) | `lint` | Find in CI what Android 16's home screen will not draw, or which download is damaged |
| [`rcdiff`](demos/rcdiff.sh) | `diff` | Review a changed `.rc` in git, where there is only "Binary files differ" |
| [`rcpatch`](demos/rcpatch.sh) | `patch` | Send 50 bytes to a watch that has yesterday's card, not the card |
| [`rc2kt`](demos/rc2kt.sh) | a decompiler | Start from a document's Compose source |

## How they fit together

**Two formats.** A document is a `.rc`. A stream between tools is the bytes of a recording,
`.rcrec`: messages with their times, one after another. So saving a stream is `> session.rcrec`,
replaying it is `cat`, and a socket, a pipe and a file are the same to `rccat`. A patch is a stream
too, one that starts after the document it is for.

**Text goes both ways.** `rccat -qa` prints all there is in a document, and `rccat -r` makes the
document that such text says, to the byte. So `sed`, `vim` or a script can edit one:

```sh
rccat -qa card.rc | sed 's/fontSize=14/fontSize=20/' | rccat -r > large.rc
```

**One way to show a value.** A field that names another value is `@42`, an operator in an
expression is `:mul`, and a color is `#ff4fc3f7`.

**One way to count.** Line 1 is the header and each operation after it is a line, in `rccat -n` and
`rclint` alike.

**One name for each player.** `rcinfo` and `rclint` call them `androidx`, `androidx-view`,
`experimental`, `wear`, and `appwidget36` and `appwidget37` for an app widget on Android 16 and 17.

```sh
# Which of a catalog's cards take an API level that Android 16 does not have?
rcinfo *.rc | awk '/^[^ ]*: / { file = $1 } $1 == "needs" && $2 > 6 { print file, $2 }'
```

## What they do not do

- They do not draw. The [desktop viewer](../rc-player/desktop) does.
- They do not read or write JSON. AndroidX has a format for that (`RemoteComposeJsonParser`), which
  tools for it should use.
- They show a document as the player's decoder does, which already took a skip that applies: a
  document with a `SKIP` at its top level is written without it. An OEM's own operations are
  refused, not guessed at.
- macOS and Linux arm64 build from the same source. CI runs Linux x64 only.

## Adding an operation or a tool

The fields of each operation are generated from the protocol's data classes when this module
builds (`generateRcOperationJson`), so a new operation needs nothing here. A tool is a `Tool` in
`TOOLS`, with its usage, and a demo named after it, which CI runs.
