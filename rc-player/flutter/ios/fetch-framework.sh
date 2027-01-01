#!/bin/sh
# Puts RcComposePlayer.xcframework in ios/Frameworks: the one a path in RC_COMPOSE_PLAYER_XCFRAMEWORK
# names (a build of this repository), or the one of release $1, checked against the SHA-256 in
# RcComposePlayer.sha256 beside this script.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
to="$here/Frameworks"
name=RcComposePlayer.xcframework
mkdir -p "$to"

if [ -n "${RC_COMPOSE_PLAYER_XCFRAMEWORK:-}" ]; then
  rm -rf "${to:?}/$name"
  cp -R "$RC_COMPOSE_PLAYER_XCFRAMEWORK" "$to/$name"
  echo local > "$to/version"
  exit 0
fi

if [ -d "$to/$name" ] && [ "$(cat "$to/version" 2>/dev/null)" = "$1" ]; then exit 0; fi
if [ ! -f "$here/RcComposePlayer.sha256" ]; then
  echo "This checkout has no released $name. Build it and set RC_COMPOSE_PLAYER_XCFRAMEWORK to its path." >&2
  exit 1
fi
zip=$(mktemp -t rc-compose-player)
trap 'rm -f "$zip"' EXIT
curl --fail --silent --show-error --location --retry 3 --output "$zip" \
  "https://github.com/yschimke/rc-players/releases/download/v$1/$name.zip"
echo "$(cat "$here/RcComposePlayer.sha256")  $zip" | shasum -a 256 -c - >/dev/null
rm -rf "${to:?}/$name"
unzip -q "$zip" -d "$to"
echo "$1" > "$to/version"
