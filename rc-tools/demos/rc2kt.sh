#!/usr/bin/env bash
# rc2kt, a decompiler. Use case: a document from a server looks right, and you want the Compose
# code for it as a start for your own.
source "$(dirname "$0")/lib.sh"

run "rc2kt speaker.rc | grep -v '^import' | head -40"
check "rc2kt speaker.rc | grep -q '@RemoteComposable'"
