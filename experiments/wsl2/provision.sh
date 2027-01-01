#!/bin/bash
# As root in Ubuntu 24.04 (WSL2 or a plain runner): the tools of README.md "For developers", then an
# unprivileged user `tester` who owns the checkout on the Linux filesystem:
#   provision.sh <clone url> <commit>
# Packages come from Ubuntu's signed archive; the two downloads are pinned by SHA-256 (rustup's from
# static.rust-lang.org, nextest's equal to the one in the install-action commit ci.yml pins).
set -euo pipefail
url=$1 commit=$2
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends build-essential ca-certificates curl git procps python3 zstd >/dev/null
id tester >/dev/null 2>&1 || useradd --create-home --shell /bin/bash tester

sudo -u tester -H env -i HOME=/home/tester PATH=/usr/bin:/bin bash -euo pipefail -s "$url" "$commit" <<'USER'
cd
get() { curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$1" "$2"; echo "$3  $1" | sha256sum -c -; }
get rustup-init https://static.rust-lang.org/rustup/archive/1.29.4/x86_64-unknown-linux-gnu/rustup-init \
    dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13
get nextest.tgz https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-0.9.148/cargo-nextest-0.9.148-x86_64-unknown-linux-gnu.tar.gz \
    223ba936714cc861a9cdedad5a8eb664dfdd69d6fbdf6cea6aa8184f523290dc
chmod +x rustup-init
./rustup-init -y -q --no-modify-path --default-toolchain none
tar -xzf nextest.tgz -C .cargo/bin cargo-nextest
git init -q goal-cup-proxy
cd goal-cup-proxy
git fetch -q --depth 1 "$1" "$2"
git checkout -q --detach FETCH_HEAD
PATH=$HOME/.cargo/bin:$PATH
rustup toolchain install 2>&1 | tail -1
cargo fetch --locked -q
echo "checkout: $(git rev-parse HEAD) on $(findmnt -n -o FSTYPE -T .) at $PWD"
rustc --version; cargo nextest --version | sed -n 1p; python3 --version; git --version; ldd --version | sed -n 1p
USER
