#!/usr/bin/env bash
# Build `rc-gpui-render` — the Rust GPUI player as a headless PNG command-line tool — and package
# it as the release asset the preview server downloads:
#
#   build/distributions/rc-gpui-render-<os>-<arch>.zip
#   build/distributions/rc-gpui-render-<os>-<arch>.zip.sha256
#
# Supported host platforms: linux-x86_64, linux-arm64, macos-arm64.
#
# The archive holds one directory, `rc-gpui-render-<os>-<arch>/`, with the executable at
# `bin/rc-gpui-render`. compose-ai-tools' `RcGpuiServerRenderer` relies on that layout; change it
# there in the same release or not at all.
#
# Before packaging, the built binary renders the title-card fixture both ways it is driven — one
# shot and as a pooled worker over the frame protocol — so an asset that cannot draw is never
# uploaded. See docs/design/RC_GPUI_RENDER.md.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="${RC_GPUI_RENDER_OUTPUT_DIR:-$repo_root/build/distributions}"

case "$(uname -s)" in
  Linux) os="linux" ;;
  Darwin) os="macos" ;;
  *) echo "error: unsupported OS $(uname -s) for rc-gpui-render" >&2; exit 1 ;;
esac

case "$(uname -m)" in
  x86_64|amd64) arch="x86_64" ;;
  aarch64|arm64) arch="arm64" ;;
  *) echo "error: unsupported arch $(uname -m) for rc-gpui-render" >&2; exit 1 ;;
esac

name="rc-gpui-render-${os}-${arch}"
archive="$output_dir/$name.zip"
stage="$(mktemp -d "${TMPDIR:-/tmp}/rc-gpui-render.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

(cd "$repo_root/rc-player-gpui" && cargo build --release --locked -p rc-player-gpui-conformance --bin rc-gpui-render)
binary="$repo_root/rc-player-gpui/target/release/rc-gpui-render"
test -x "$binary"

"$repo_root/scripts/check-gpui-render.sh" "$binary"

mkdir -p "$stage/$name/bin" "$output_dir"
cp "$binary" "$stage/$name/bin/rc-gpui-render"
cp "$repo_root/LICENSE" "$stage/$name/LICENSE"

if [ "$os" = "macos" ]; then
  codesign --force --sign - "$stage/$name/bin/rc-gpui-render"
  codesign --verify --strict "$stage/$name/bin/rc-gpui-render"
fi

rm -f "$archive" "$archive.sha256"
(cd "$stage" && zip -qry "$archive" "$name")
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$output_dir" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256")
else
  (cd "$output_dir" && shasum -a 256 "$(basename "$archive")" > "$(basename "$archive").sha256")
fi
unzip -tq "$archive"
echo "$archive"
