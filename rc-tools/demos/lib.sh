# What every demo starts with: the tools on the PATH, documents to work on, and a directory to
# work in. Sourced, not run.
set -euo pipefail

DEMOS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$DEMOS/../.." && pwd)

# Builds of this repository; RCTOOLS names another binary.
if [[ -z "${RCTOOLS:-}" ]]; then
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) target=linuxX64 ;;
    Linux-aarch64) target=linuxArm64 ;;
    Darwin-arm64) target=macosArm64 ;;
    *) echo "no build of the tools for this machine" >&2; exit 1 ;;
  esac
  for build in release debug; do
    RCTOOLS="$REPO/rc-tools/build/bin/$target/${build}Executable/rctools.kexe"
    [[ -x "$RCTOOLS" ]] && break
  done
fi
if [[ ! -x "$RCTOOLS" ]]; then
  echo "build the tools first: rc-tools/install.sh" >&2
  exit 1
fi

WORK=$(mktemp -d)
trap 'jobs -p | xargs -r kill 2>/dev/null || true; rm -rf "$WORK"' EXIT
"$DEMOS/../install.sh" --links-only "$RCTOOLS" "$WORK/bin"
# Programs of their own, which only their demos need: rc-tools:installJvmDist builds them.
for tool in rcrender json2rc rc2json rcq; do
  program="$REPO/rc-tools/build/install/rcrender-jvm/bin/$tool"
  [[ ! -x "$program" ]] || ln -s "$program" "$WORK/bin/$tool"
done
export PATH="$WORK/bin:$DEMOS/../scripts:$PATH"

CORPUS="$REPO/scripts/rc-catalog-corpus/corpus"
cp "$REPO/scripts/prepared-card/speaker.rc" "$WORK/speaker.rc"
cp "$CORPUS/titlecard__ideal__default__compact.rc" "$WORK/titlecard.rc"
cp "$REPO/renders/rcrec-tools/demo.rcrec" "$WORK/cart.rcrec"
cd "$WORK"

# For the demo of a tool that runs on a JVM.
needs() {
  if ! command -v "$1" >/dev/null; then
    echo "build it first: ./gradlew :rc-tools:installJvmDist" >&2
    exit 1
  fi
}

say() { printf '\n# %s\n' "$*"; }

# Shows a command, then runs it: what is printed is what was run.
run() {
  printf '$ %s\n' "$1"
  # A pipe into head ends the tool before it with SIGPIPE, which is no failure.
  (set +o pipefail; eval "$1")
}

# The same, for a command whose failure is the point.
run_failing() {
  printf '$ %s\n' "$1"
  local status=0
  (eval "$1") || status=$?
  printf '(exit status %s)\n' "$status"
  [[ $status -ne 0 ]]
}

# Stops the demo when what it claims is not so.
check() {
  if ! (set +o pipefail; eval "$1"); then
    echo "the demo is wrong: $1" >&2
    exit 1
  fi
}

# Starts a command in the background, and waits until its standard error says it is ready.
serve() {
  printf '$ %s &\n' "$1"
  local log="$WORK/serve.$RANDOM.log"
  bash -c "exec $1" 2> >(tee "$log" >&2) &
  SERVER=$!
  for _ in $(seq 50); do
    grep -q 'serving\|listening' "$log" 2>/dev/null && return
    sleep 0.1
  done
  echo "it did not start: $1" >&2
  exit 1
}
