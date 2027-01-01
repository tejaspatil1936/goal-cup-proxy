#!/bin/bash
# One part of the offline checks, as the unprivileged user provision.sh made, from the checkout it
# made. The tests are the repository's own; only `smoke` is new.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PATH="$HOME/.cargo/bin:$PATH" CARGO_INCREMENTAL=0
echo "user $(id -un), $(uname -r), checkout on $(findmnt -n -o FSTYPE -T .) at $PWD"
case "$1" in
gate) sh scripts/gate.sh fast --part rust ;;
build) # the two binaries `smoke` runs, without the tests
    cargo build --locked -p goalcup-verify
    cargo build --locked -p goalcup --features test-hooks
    ;;
scripts)
    python3 -m unittest scripts/test_install.py
    python3 scripts/pad/selftest --bin target/debug
    ;;
install) # the participant's own command (README.md, Quick start), into a temporary prefix
    prefix=$(mktemp -d)
    curl -fsSL https://github.com/agentcommunity/goal-cup-proxy/releases/latest/download/install.sh |
        sh -s -- --prefix "$prefix"
    "$prefix/bin/goalcup" --version
    "$prefix/bin/goalcup-verify" --version
    ;;
smoke) bash experiments/wsl2/smoke.sh "$2" "$PWD/target/debug" ;;
*) exit 2 ;;
esac
