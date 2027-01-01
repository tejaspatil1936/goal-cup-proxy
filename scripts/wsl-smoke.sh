#!/bin/sh
# The WSL2 checks no Rust test makes, because they need a real Windows drive: goalcup warns about and
# refuses a folder on C:, creates nothing there, and still records a run on the Linux filesystem.
#
#   sh scripts/wsl-smoke.sh [<bin>]
#
# Run it after `sh scripts/gate.sh fast --part rust`: <bin> holds that build's goalcup and
# goalcup-verify (default: target/debug). Offline: GOALCUP_SERVER=off, a stand-in harness, and a
# build with test hooks, which skips the TLS probe of a model host that a release build makes. It
# writes only temporary folders, one of them on C:. Exit 0 every check passed, 1 one failed, 2 it
# could not run.
set -eu

stop() {
    echo "wsl-smoke: $*" >&2
    exit 2
}
case "$(uname -r)" in
4.4.*) stop "this is WSL1" ;;
*microsoft* | *WSL2*) ;;
*) stop "this is not WSL2" ;;
esac
bin=$(cd "${1:-target/debug}" && pwd) || stop "no folder ${1:-target/debug}"
[ -x "$bin/goalcup-verify" ] || stop "no goalcup-verify in $bin"
grep -qa GOALCUP_TEST_UPSTREAM "$bin/goalcup" || stop "$bin/goalcup is missing or has no test hooks"

linux=$(mktemp -d)
trap 'rm -rf "$linux" ${windows:+"$windows"}' EXIT
windows=$(mktemp -d /mnt/c/goalcup-smoke.XXXXXX) || stop "cannot write to /mnt/c"
mkdir -p "$linux/bin" "$linux/home" "$linux/a/project" "$windows/project"
printf '#!/bin/sh\necho 1.0.0\n' >"$linux/bin/claude"
chmod 755 "$linux/bin/claude"
cat >"$linux/tester.toml" <<'EOF'
id = "tester"
name = "Tester"
program = "sh"
skills_dir = "{home}/skills"
first_screen = "Press Enter."
args = ["-c", "exit 7"]
EOF

# goalcup <folder to run in> <GOALCUP_HOME> <arguments>: sets $out and $code.
goalcup() {
    at=$1 home=$2
    shift 2
    code=0
    out=$(cd "$at" && env -i PATH="$linux/bin:/usr/bin:/bin" HOME="$linux/home" GOALCUP_HOME="$home" \
        GOALCUP_SERVER=off GOALCUP_NO_BROWSER=1 "$bin/goalcup" "$@" 2>&1 </dev/null) || code=$?
}
setup() { goalcup "$linux" "$1" setup --harness claude-code-cli --yes; }
start() { goalcup "$1" "$2" start --practice --connector "$linux/tester.toml"; }

failed=0
# check <what> <command>: the command's exit code decides; a failure shows goalcup's last output.
check() {
    what=$1
    shift
    if "$@"; then
        echo "ok    $what"
    else
        printf 'FAIL  %s\n      exit %s, output:\n%s\n' "$what" "$code" "$out"
        failed=1
    fi
}
on_drive() { case "$out" in *"Windows drive (9p)"*) ;; *) return 1 ;; esac; }
off_drive() { [ "$code" = 0 ] && ! on_drive; }
sleep_line() { case "$out" in *"Windows sleep"*) ;; *) return 1 ;; esac; }
refused() { [ "$code" = 1 ] && on_drive && [ ! -e "$1" ] && [ -z "$(ls -A "$2")" ]; }

setup "$linux/b/setup"
check "setup on the Linux filesystem: no drive warning" off_drive
check "setup says to keep Windows awake" sleep_line
setup "$windows/setup"
check "setup with GOALCUP_HOME on C: warns" on_drive
start "$windows/project" "$linux/b/refused"
check "start in a folder on C: is refused and creates nothing" refused "$linux/b/refused" "$windows/project"
start "$linux/a/project" "$windows/refused"
check "start with GOALCUP_HOME on C: is refused and creates nothing" refused "$windows/refused" "$linux/a/project"

# The control for the two refusals: the same start, all on the Linux filesystem.
start "$linux/a/project" "$linux/b/run"
check "start on the Linux filesystem gives the harness's exit code" [ "$code" = 7 ]
out=$("$bin/goalcup-verify" check "$linux"/b/run/runs/*/*/rec 2>&1) && code=0 || code=$?
check "goalcup-verify passes that record" [ "$code" = 0 ]

if [ "$failed" = 0 ]; then echo "wsl-smoke: PASS"; else echo "wsl-smoke: FAIL"; fi
exit "$failed"
