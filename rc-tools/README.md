# rc-tools

Small command line tools for Remote Compose documents (`.rc`) and streams (`.rcrec`), after the
Unix tools that do the same for text. Each does one thing, reads standard input when it is given no
file, writes to standard output, and says with its exit status how it went, so they work in pipes
and scripts, with each other and with the tools already there.

They are one native program with no JVM to start: `rccat` on a document takes a few milliseconds.
Four are programs for a JVM and take a second or so to start: `rcrender`, since it draws with the
Compose player, and `json2rc`, `rc2json` and `rcq`, since they are AndroidX's own code.
It is a sample of what `rc-player-edit` and `rc-player-edit-stream` can do in Kotlin/Native, and is
not published to Maven.

## Installing

From the release after 4.22.0, each [release](https://github.com/yschimke/rc-players/releases) has
the tools as `rc-tools-linux-x64.zip`, `rc-tools-linux-arm64.zip` and `rc-tools-macos-arm64.zip`.
Unpack one anywhere and put its `bin` on the `PATH`. The four JVM programs need Java 17 or later, and
on Linux `rcrender` needs the graphics libraries that a desktop has and a server may not:
`apt install libgl1 libegl1 libx11-6 libfontconfig1`. The others need nothing.

```sh
curl -fLO https://github.com/yschimke/rc-players/releases/latest/download/rc-tools-linux-x64.zip
unzip -q rc-tools-linux-x64.zip -d ~/.local/share
export PATH="$HOME/.local/share/rc-tools-linux-x64/bin:$PATH"
```

Or from this repository, on Linux x64 or a Mac with Apple silicon:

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
| [`rcsed`](demos/rcsed.sh) | `sed` | Translate or fix a card with no source, or a directory of them |
| [`rcawk`](demos/rcawk.sh) | `awk` | Where do the bytes go? Fill in a named value, or make every padding half as large again |
| [`rcedit`](demos/rcedit.sh) | `strip` | Make a card safe for a home screen widget on Android 16; make a document smaller |
| [`rcdiff`](demos/rcdiff.sh) | `diff` | Review a changed `.rc` in git, where there is only "Binary files differ" |
| [`rcpatch`](demos/rcpatch.sh) | `patch` | Send 50 bytes to a watch that has yesterday's card, not the card |
| [`rcsocat`](demos/rcsocat.sh) | `socat` | See the file you are editing on a real phone; record what a live server sends |
| [`rctar`](demos/rctar.sh) | `tar` | Take the moment that was wrong out of a tester's recording, as a document |
| [`rcrender`](demos/rcrender.sh) | `rsvg-convert` | See what an edit does, with no phone; check that a catalog still draws the same |
| [`json2rc`](demos/json2rc.sh) | `protoc --encode` | Make a card from a template with `jq`, or a hundred of them, with no Compose |
| [`rc2json`](demos/rc2json.sh) | `protoc --decode` | Ask anything of a document that `jq` can ask |
| [`rcq`](demos/rcq.sh) | `jq` | The same in one step, for a whole catalog: a table of its cards, or a check for CI |
| [`rc2kt`](demos/rc2kt.sh) | a decompiler | Start from a document's Compose source |

## Scripts

What a few of the tools do together with ones that were already there. Each is short, to use as it
is or to start from, and has a demo of the same name.

| Script | With | For |
| --- | --- | --- |
| [`localize.sh`](scripts/localize.sh) ([demo](demos/localize.sh)) | `curl` | Download the images and fonts that a card takes from elsewhere, and put them in it, or point at the files |
| [`query-card.sh`](scripts/query-card.sh) ([demo](demos/query-card.sh)) | `watch`, `sqlite3`, `jq` | Show the answer to a SQL query on every screen in the building, as it changes |
| [`mail-merge.sh`](scripts/mail-merge.sh) ([demo](demos/mail-merge.sh)) | `sqlite3`, `jq`, `img2pdf` | A birthday card or a flyer for each person in a spreadsheet, as PDF pages of A6, Letter or any paper, or several to a sheet |

## How they fit together

**Two formats.** A document is a `.rc`. A stream between tools is the bytes of a recording,
`.rcrec`: messages with their times, one after another. So saving a stream is `> session.rcrec`,
replaying it is `cat`, and a socket, a pipe and a file are the same to `rccat`. A patch is a stream
too, one that starts after the document it is for.

**Documents one after another are a stream too,** each the next version, so a card that updates
itself needs no more than the shell. `rcsocat` reads them from a pipe, and `rctar -c` makes a
recording of them. With `watch`, write a file and serve that:

```sh
while sleep 60; do rcawk -w -f fill.awk card.rc; done | rcsocat - WS-LISTEN:8080
watch -n 60 'rcawk -w -f fill.awk card.rc > live.rc'     # and: rcsocat WATCH:live.rc WS-LISTEN:8080
```

**Text goes both ways.** `rccat -qa` prints all there is in a document, and `rccat -r` makes the
document that such text says, to the byte. So `sed`, `vim` or a script can edit one:

```sh
rccat -qa card.rc | sed 's/fontSize=14/fontSize=20/' | rccat -r > large.rc
```

**`rcsed` and `rcawk` do that in one step,** and know what a document is besides: an operation that
goes takes its container with it, and what they write is a document or an error. `rcsed` is GNU sed
over the lines of `rccat -qa`, all of it but `e`. `rcawk` is POSIX awk with much of gawk's, and an
operation's fields are variables. [`compare/run.sh`](compare/run.sh) runs 315 scripts with both and
with GNU sed and gawk, on two documents, and wants the same output. Where awks differ, `rcawk`
takes `010` as ten, as POSIX and mawk do, and not as gawk's eight.

```sh
rcsed -i 's/"Hello/"Bonjour/' *.rc
rcawk -w 'op == "TextData" && name(id) == "USER:title" { text = "Hi" }' card.rc > filled.rc
```

**Edits that need more than a line have names.** `rcedit -l` lists them, and the places that name a
set of them: `rcedit appwidget36 card.rc > widget.rc` makes what an Android 16 widget can play, says
what will look different, and checks the result as `rclint -p appwidget36` does. Of the 826
documents in this repository it makes 706 pass, where none did, and says of the rest what is left.

**A document that reads its own data can be made plain.** `rcedit -s order=order.json data card.rc`
writes the data into a document that has the
[structured data operations](../docs/design/RC_STRUCTURED_DATA.md): loops are written out, values
are constants, and what a tap did to the data becomes a named host action, such as `set order.items[id=a].qty`. The same step comes
first before any other edit, such as `appwidget36`: see [`demos/flatten.sh`](demos/flatten.sh).

**So can one that has an extension.** `rcedit lower card.rc` writes
[localised text, graphs, live media and part visibility](../docs/design/RC_EXTENSION_LOWERING.md) with
ordinary operations, and says what will be different. A graph's readings come from a file:
`rcedit -r temperature=day.csv lower card.rc`. An edit for a place, such as `appwidget36`, does it
first.

**JSON is AndroidX's, both ways,** so `jq` is the tool for it. `json2rc` runs AndroidX's parser of
the JSON that a person or a script writes. `rc2json` prints what AndroidX's own operations say of
themselves:

```sh
jq '.header.width = 600' card.json | json2rc | rcrender > wide.png
rcq -r '.. | objects | select(.type == "TextData").text' card.rc
```

`rcq` is `rc2json` and a jq in one: [jackson-jq](https://github.com/eiiches/jackson-jq), jq 1.7 for
a JVM. [`compare/jq.sh`](compare/jq.sh) asks 70 questions with it and with jq, and wants the same
answers. It has no dates, `input`, `halt` or `$ENV`; `rc2json card.rc | jq` has.

**`rcrender -i` keeps a document playing** for a program that shows pictures, such as a terminal.
It replaces the image, in one step, each time it is asked for one, and then says so. So the other
program sets the pace, and what it doesn't ask for isn't drawn:

```sh
rcrender -g 800x480 -i now.png card.rc
{"type":"frame","bytes":15116}
```

Its standard input takes a JSON object a line, with the types and fields of `rcli stream`:

| Message | For |
| --- | --- |
| `{"type":"request_frame"}` | The next picture. The answer waits until there is something new to draw |
| `{"type":"resize","columns":80,"rows":24,"cellPixelWidth":10,"cellPixelHeight":20}` | A new size, in cells of so many pixels (10 by 20, until told) |
| `{"type":"mouse_event","kind":"press","col":4,"row":2}` | Also `release`, `move`, `drag` and `wheel` with `scrollDeltaY`; `pixelX` and `pixelY` are more precise |
| `{"type":"key_event","key":"char","char":"h"}` | Typing. Or a key's name: `enter`, `tab`, `escape`, `backspace`, `delete`, `space`, `up`, `down`, `left`, `right`, `home`, `end`, `page_up`, `page_down` |
| `{"type":"set_variable","name":"USER:title","stringValue":"Hi"}` | A named value, which can also be a `floatValue`, `intValue`, `booleanValue` or `colorValue` |
| `{"type":"set_theme","theme":"dark"}` | Dark, or `light` |
| `{"type":"shutdown"}` | The end, as is the end of the input |

Tab and the arrows move the focus, which has an outline until the mouse is used, and Enter presses
what has it. A `host_action` line says what the document asks of its host, and an `error` line that
a message made no sense; the document plays on.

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

- They have no JSON of their own, and `rc2json | json2rc` is not a round trip: AndroidX has one
  JSON to write by hand, with no way to say much of what Compose captures (it has no color
  expressions, images or drawing around content), and another that its operations print. To change
  a document that exists use `rcsed` or `rcawk`.
- `rcsed` and `rcawk` work on documents, not on a stream's messages; `rccat stream.rcrec | awk` does.
- They show a document as the player's decoder does, which already took a skip that applies: a
  document with a `SKIP` at its top level is written without it. An OEM's own operations are
  refused, not guessed at.
- macOS and Linux arm64 build from the same source. CI runs the tests and demos on Linux x64 only;
  the packed tools are tried on all three before a release has them.

## Packing them

[`scripts/package-rc-tools.sh`](../scripts/package-rc-tools.sh) makes a release's zip, and
[`scripts/check-rc-tools.sh`](../scripts/check-rc-tools.sh) unpacks one and tries it.
[`rc-tools-package.yml`](../.github/workflows/rc-tools-package.yml) does both for each platform.

## Adding an operation or a tool

The fields of each operation are generated from the protocol's data classes when this module
builds (`generateRcOperationJson`), so a new operation needs nothing here. A tool is a `Tool` in
`TOOLS`, with its usage, and a demo named after it, which CI runs.
