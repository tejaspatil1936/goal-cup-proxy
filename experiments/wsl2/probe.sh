#!/bin/bash
# Runs as root inside the WSL distribution. Proves a real WSL2 kernel, then the plain Linux facts a
# recorder needs: processes, signals, file locks, loopback. Opens no connection off this machine.
set -euo pipefail
row() { printf 'ROW | %s | %s | %s\n' "$1" "$2" "$3"; }
trap 'row "linux probe" FAIL "stopped at line $LINENO"' ERR

release=$(cat /proc/sys/kernel/osrelease)
. /etc/os-release
root_fs=$(findmnt -n -o FSTYPE /)
echo "kernel:      $(uname -srvm)"
echo "distro:      $PRETTY_NAME"
echo "init (pid1): $(cat /proc/1/comm)"
echo "cpus/memory: $(nproc) / $(free -h | awk '/^Mem:/{print $2}')"
echo "user:        $(id)"
echo "mounts:"
findmnt -n -l -o TARGET,FSTYPE,OPTIONS | grep -E '^(/ |/mnt/|/tmp |/run |/dev/shm )' | cut -c1-150
df -hT / | tail -1

# WSL1 is a fixed 4.4.0-<build>-Microsoft with no ext4 root. Both must say WSL2.
case "$release" in
4.4.*) row "WSL2 kernel" FAIL "WSL1 kernel $release"; exit 1 ;;
*microsoft* | *WSL2*) row "WSL2 kernel" PASS "$release" ;;
*) row "WSL2 kernel" FAIL "not a WSL kernel: $release"; exit 1 ;;
esac
[ "$root_fs" = ext4 ]
row "root filesystem" PASS "$root_fs"
row "Windows drive mount" PASS "/mnt/c is $(findmnt -n -o FSTYPE /mnt/c | tail -1)"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sleep 300 &
child=$!
kill -0 "$child"
kill -TERM "$child"
code=0; wait "$child" || code=$?
[ "$code" = 143 ]
row "process and signal" PASS "child ended by SIGTERM (exit $code)"

exec 9>"$work/lock"
flock -n 9
if (exec 8>"$work/lock"; flock -n 8); then false; fi
row "flock" PASS "a second holder is refused"

python3 - <<'PY'
import socket, threading
server = socket.create_server(("127.0.0.1", 0))
def echo():
    conn, _ = server.accept()
    with conn:
        conn.sendall(conn.recv(64))
threading.Thread(target=echo, daemon=True).start()
with socket.create_connection(server.getsockname(), timeout=5) as c:
    c.sendall(b"goalcup")
    assert c.recv(64) == b"goalcup"
PY
row "loopback TCP" PASS "127.0.0.1 echo"
echo LINUX-PROBE-COMPLETE
