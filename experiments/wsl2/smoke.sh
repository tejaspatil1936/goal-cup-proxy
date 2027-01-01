#!/bin/bash
# The platform checks no Rust test covers (crates/goalcup/tests/cli_folder.rs: "there is no WSL box"),
# through the real command:  smoke.sh linux|wsl1|wsl2 <folder with goalcup and goalcup-verify>
#
# Give it the debug build: with `test-hooks` on, setup and start skip their TLS probe of the provider
# (crates/goalcup/src/proxy/mod.rs, inspected_network), so nothing here leaves the machine.
# GOALCUP_SERVER=off, a stand-in harness, temporary homes. Exit 1 when a row fails.
set -uo pipefail
mode=$1
[ "$(id -u)" != 0 ] || { echo "run as a normal user" >&2; exit 2; }

work=$(mktemp -d)
win=
[ "$mode" != wsl2 ] || win=$(mktemp -d /mnt/c/Users/Public/goalcup-smoke.XXXXXX) || exit 2
bad=0
row() { printf 'ROW | %s | %s | %s\n' "$1" "$2" "$3"; [ "$2" != FAIL ] || bad=1; }
# has <row> <text>: the last output ($out) holds the text.
has() { case "$out" in *"$2"*) row "$1" PASS "says: $2" ;; *) row "$1" FAIL "does not say: $2" ;; esac; }
# is <row> <want> <got>
is() { if [ "$3" = "$2" ]; then row "$1" PASS "${2:-none}"; else row "$1" FAIL "wanted '$2', got '$3'"; fi; }
hasnt() { case "$out" in *"$2"*) row "$1" FAIL "says: $2" ;; *) row "$1" PASS "does not say: $2" ;; esac; }

mkdir -p "$work/bin" "$work/home"
cp "$2/goalcup" "$2/goalcup-verify" "$work/bin/" || exit 2 # a path of its own, for pgrep below
bin=$work/bin
# As release.yml tells the two builds apart. Without the hooks setup and start would reach a provider.
grep -qa GOALCUP_TEST_UPSTREAM "$bin/goalcup" || { echo "smoke: $2/goalcup has no test hooks" >&2; exit 2; }
printf '#!/bin/sh\necho "2.1.312 (Claude Code)"\n' >"$work/bin/claude"
chmod 755 "$work/bin/claude"
cat >"$work/tester.toml" <<'T'
id = "tester"
name = "Tester"
program = "sh"
skills_dir = "{home}/skills"
first_screen = "Press Enter."
args = ["-c", "exit 7"]
T

# gc <project folder> <GOALCUP_HOME> <args>: goalcup with nothing of this user's environment.
gc() {
    local at=$1 home=$2
    shift 2
    out=$(cd "$at" && env -i PATH="$work/bin:/usr/bin:/bin" HOME="$work/home" GOALCUP_HOME="$home" \
        GOALCUP_SERVER=off GOALCUP_NO_BROWSER=1 timeout 120 "$bin/goalcup" "$@" 2>&1 </dev/null)
    code=$?
    echo "--- goalcup $* (in $at, GOALCUP_HOME=$home): exit $code"
    echo "$out"
}
setup() { gc "$work" "$1" setup --harness claude-code-cli --yes; }
start() { gc "$1" "$2" start --practice --connector "$work/tester.toml"; }
# refused <row> <folder> <text>: start in an empty <folder> is refused with <text>, creating nothing.
refused() {
    start "$2" "$work/b/refused"
    has "$1" "$3"
    if [ "$code" = 1 ] && [ ! -e "$work/b/refused" ] && [ -z "$(ls -A "$2")" ]; then
        row "$1: nothing created" PASS "exit 1"
    else
        row "$1: nothing created" FAIL "exit $code, folder holds: $(ls -A "$2")"
    fi
}

echo "goalcup: $("$bin/goalcup" --version), kernel $(uname -r), $(findmnt -n -o FSTYPE -T "$work") at $work"
mkdir -p "$work/a/p"

if [ "$mode" = wsl1 ]; then
    setup "$work/gc"
    has "WSL1: setup warns" "This is WSL1"
    refused "WSL1: start is refused" "$work/a/p" "This is WSL1"
else
    setup "$work/gc"
    is "setup --yes: exit code" 0 "$code"
    hasnt "setup, Linux folder: no drive warning" "Windows drive"
    if [ "$mode" = wsl2 ]; then
        has "setup: the WSL sleep line" "set Windows sleep to Never"
        setup "$win/gc"
        has "setup, GOALCUP_HOME on C: warns" "goalcup's folder (GOALCUP_HOME) is on a Windows drive (9p)"
        mkdir "$win/p"
        refused "start in a folder on C: is refused" "$win/p" "It is on a Windows drive (9p)"
        start "$work/a/p" "$win/gc2"
        has "start, GOALCUP_HOME on C: is refused" "goalcup's folder (GOALCUP_HOME) is on a Windows drive (9p)"
    fi

    # One whole local-only run: the watchdog, the recorder, the harness's exit code, the sealed part.
    start "$work/a/p" "$work/b/gc"
    is "offline run: the harness's exit code" 7 "$code"
    status=$(find "$work/b/gc/runs" -name status.json 2>/dev/null | head -1)
    if [ -n "$status" ] && grep -q '"sealed"' "$status"; then
        row "offline run: part sealed" PASS "status.json"
        "$bin/goalcup-verify" check "$(dirname "$status")"
        is "offline run: goalcup-verify check exit code" 0 $?
    else
        row "offline run: part sealed" FAIL "no sealed status.json"
    fi
    is "offline run: processes left" "" "$(pgrep -u "$(id -u)" -f "$bin/goalcup")"
fi

rm -rf "$work" ${win:+"$win"}
[ "$bad" = 0 ] && echo SMOKE-PASS
exit "$bad"
