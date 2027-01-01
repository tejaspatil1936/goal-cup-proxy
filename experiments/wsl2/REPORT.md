# WSL2 on GitHub-hosted Windows runners: experiment report

For the Goal Cup Proxy maintainer. Base: upstream `main` at `09ccd7d` (goalcup 1.2.1). Date: 1 January 2027.

**Answer: yes.** A standard `windows-2025` runner boots WSL2 Ubuntu with no workaround, and the
repository's 1001 Rust tests pass inside it. This is offline evidence. No real harness, no sign-in and
no upload to a Goal Cup server was tested.

## Results

| Item | Result | Evidence |
|---|---|---|
| Linux offline baseline (`ubuntu-24.04`) | PASS | 1001 of 1001 Rust tests, `test_install.py`, pad `selftest`, smoke |
| Windows/WSL2 infrastructure | PASS | 2 of 2 probes, on two CPU models |
| Windows/WSL2 offline compatibility | PASS | 1001 of 1001 Rust tests, `test_install.py`, pad `selftest`, the released `install.sh`, 11 of 11 smoke rows |
| WSL1 refusal, on a real WSL1 kernel | PASS | 3 of 3 rows |
| Real harness, signed in, on WSL2 | NOT RUN | needs an account; [steps below](#a-signed-in-practice-test-on-windows) |
| Server-side check of the sealed upload from WSL2 | NOT RUN | needs the organizer's read-only credentials |
| A long run, Windows sleep or restart, Windows 11 desktop | NOT RUN | a hosted runner cannot show these |

| Run | What | Result |
|---|---|---|
| [53128107213](https://github.com/tejaspatil1936/goal-cup-proxy/actions/runs/53128107213) | probe, first attempt | PASS |
| [53128669797](https://github.com/tejaspatil1936/goal-cup-proxy/actions/runs/53128669797) | probe, second machine | PASS |
| [53128789020](https://github.com/tejaspatil1936/goal-cup-proxy/actions/runs/53128789020) | offline suite, Linux and WSL2 | every Linux and WSL2 step PASS; the job is red for its WSL1 step (below) |
| [53131091390](https://github.com/tejaspatil1936/goal-cup-proxy/actions/runs/53131091390) | WSL1 refusal | PASS |
| [53131091407](https://github.com/tejaspatil1936/goal-cup-proxy/actions/runs/53131091407) | offline suite again, final scripts | every step PASS: 1001 of 1001 on both, 11 of 11 smoke rows on WSL2 |

Four other attempts or steps failed or were cancelled, all from faults in these scripts and none from goalcup:
the runner image's `XDG_CONFIG_HOME` reached the Linux test user (53128669820); `useradd` did not start
in the WSL1 copy (the WSL1 step of 53128789020); `ldd | head -1` died of SIGPIPE (53130644334); and
53130644305 was replaced by the next push.

## Environment

| | Windows/WSL2 | Linux baseline |
|---|---|---|
| Host | Windows Server 2025 Datacenter, build 26100, x64, 4 CPUs, 16 GB, image `win25-vs2026` 20261213.340.1 | Ubuntu 24.04 runner |
| CPU seen | AMD EPYC 7763; AMD EPYC 9V45 | not recorded |
| WSL | 3.0.5.0, default version 2, as shipped in the image | none |
| Kernel | `6.18.58.1-microsoft-standard-WSL2` | `7.0.0-1020-azure` |
| Ubuntu | 24.04.5 LTS, systemd as pid 1, 4 CPUs, 7.8 GB, glibc 2.39 | 24.04, glibc 2.39 |
| File systems | `/` is ext4; `/mnt/c` and `/mnt/d` are 9p | ext4 |
| Tools | Rust 1.99.0, cargo-nextest 0.9.148, Python 3.12.3 | the same |
| Time for `gate.sh fast --part rust`, build included | 642 s | 583 s |
| WSL1 kernel, refusal check only | `4.4.0-26100-Microsoft` | none |

## What is new for Goal Cup

`crates/goalcup/src/cli/folder.rs` says of its WSL check: "no box runs WSL, so it has never run". It has
now run, through the real command, and it is right in every case tried:

- WSL2 and WSL1 are told apart from the real kernel release strings.
- `goalcup start` refuses a project folder on `C:` and a `GOALCUP_HOME` on `C:`, names `9p`, and creates nothing.
- `goalcup setup` warns about a `GOALCUP_HOME` on `C:`, and says to set Windows sleep to Never.
- A local-only run with a stand-in harness passes the exit code through, seals, leaves no process, and
  `goalcup-verify check` exits 0.

One observation, not a failure: on WSL1 `goalcup setup` prints "This is WSL1, which cannot run goalcup."
and then `Ready.` and exits 0. The code does this on purpose (no machine warning holds back `Ready.`).
`goalcup start` then refuses.

## Limits

- GitHub's [runner docs](https://docs.github.com/en/actions/concepts/runners/github-hosted-runners) say
  nested virtualization is "technically possible" but "not officially supported". It can stop working,
  so do not make this a required check.
- The host is Windows Server 2025, not a participant's Windows 11. WSL is the same Microsoft package.
- The smoke run records no model request. The Rust tests cover recording, against loopback fakes.
- The gate's `lint` and `rest` parts (Worker, SQL, docs) did not run in WSL2: they do not depend on the platform.
- Smoke uses the debug build. Its test hooks switch off the TLS probe of `api.anthropic.com` that a release
  build makes in `setup` and `start`. `smoke.sh` refuses a build without them.

## The workflows

| File | What it does |
|---|---|
| `.github/workflows/experiment-wsl2-probe.yml`, `probe.sh` | Boots WSL2 and proves kernel, file system, signals, `flock`, loopback. About 3 minutes. |
| `.github/workflows/experiment-wsl2-offline.yml`, `provision.sh`, `run.sh`, `smoke.sh` | The same scripts on Linux and WSL2. About 15 minutes. |
| `.github/workflows/experiment-wsl1-refusal.yml` | goalcup on a real WSL1 kernel. About 5 minutes. |

Each runs on one branch of one fork, with `contents: read`, no secret and no schedule. The one action is
`actions/checkout`, at the commit `ci.yml` pins. Downloads are pinned by SHA-256 or come from Ubuntu's
signed archive. Standard runners are free for public repositories.

## Proposed test layers

| Layer | Where | When | Required check |
|---|---|---|---|
| Linux offline baseline | `ci.yml`, as today | every pull request | yes, as today |
| WSL2 capability | first step of the WSL2 job: stop as INCONCLUSIVE when version 2 does not boot | with the next row | no |
| WSL2 offline | one manual workflow: `gate.sh fast --part rust`, then `smoke.sh wsl2` | before a release, or after a change to `cli/folder.rs`, `cli/awake.rs`, the watchdog or `install.sh` | no |
| Real harness on Windows | a person, on Windows 11 | once per release | no |
| Sealed upload | organizer: `fetch-run.sh`, then `goalcup-verify check --server` | after the row above | no |

If hosted WSL2 stops working, the same scripts run on any Windows 11 PC, or on a Windows VM whose host
exposes nested virtualization. Microsoft's docs say an Azure VM needs Trusted Launch off for it.

## Smallest upstream change

1. `.github/workflows/wsl2.yml`: the `wsl2` job of the offline workflow, started by `workflow_dispatch` only.
2. `scripts/wsl-smoke.sh`: `smoke.sh` with its `wsl2` and `linux` modes.
3. The Windows row of the README platforms table: "WSL2: the Rust tests and the Windows-drive refusal pass
   on a hosted runner (Windows Server 2025, Ubuntu 24.04). No real harness run."

Leave `crates/` alone for now, even the "never run" comment: `scripts/pad/table` lists `crates/` in
`GUARDED`, so a change there makes the 1.2.1 release rows stale. `TODO.md` is maintainer-owned.
Leave out the WSL1 check and the separate probe: they answered their question once.

## A signed-in practice test on Windows

Use your own Windows 11 computer or VM, never a hosted runner: it needs a login, and public logs are public.

1. In PowerShell: `wsl --install -d Ubuntu`, then `wsl -l -v`. Expected: `VERSION` is `2`.
2. Set Windows sleep to Never.
3. In Ubuntu, in `~`, install goalcup with the README's command, and install the harness inside Ubuntu. Run
   `command -v claude`: a path under `/mnt/c` is the Windows copy and is wrong.
4. Run `goalcup setup`, sign in, quit the harness. Expected: `Ready.` and no Windows-drive line.
5. Run `d=$(mktemp -d) && cd "$d" && goalcup start --practice`, and approve it in the browser. With no
   browser in Ubuntu, set `GOALCUP_NO_BROWSER=1` and open the printed address in Windows.
6. Ask for a small task that uses one subagent. Wait for the stop at about ten minutes.
7. Keep `goalcup --version`, the harness version, `wsl --version`, `uname -r`, the end screen and
   `goalcup status`. Expected: model requests above 0 and the upload complete.
8. Run `goalcup-verify check <entry folder>`. Expected: exit 0, or 1 when uploaded part files are already
   pruned or a loss is named. Exit 2 is a failure.
9. Send the maintainer the run id, so an organizer can check the server's copy. Send no record, token or
   transcript.
