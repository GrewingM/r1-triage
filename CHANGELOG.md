# Changelog

All notable changes to r1-triage. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow SemVer.

## [2.2.2] - 2026-11-30

### Changed
- Three messages and comments in `triage.sh` said "self-update" when they meant
  rabbit-agent installing its own updates. They now name rabbit-agent, so they can't
  be read as the skill changing itself (it never does: `triage.sh` only reads).
  SkillSpector reported them as self-modification (RA1, HIGH). No behaviour change.

## [2.2.1] - 2026-11-29

### Fixed
- `triage.sh` and `SKILL.md` in the ClawHub package had Windows (CRLF) line
  ends, because 2.2.0 was published from a Windows checkout. Under bash on Linux
  the carriage returns stop the script before it checks anything
  (`set: -: invalid option`, then `syntax error near unexpected token $'in\r'`).
  The files now have LF line ends; the content is otherwise unchanged. If you
  installed 2.2.0, update, or run `sed -i 's/\r$//' triage.sh`.
- The repository has a `.gitattributes` (`* text=auto eol=lf`), so every
  checkout, Windows included, has LF line ends and the published package matches
  GitHub byte for byte. The tests now check the shipped files for CR bytes
  instead of stripping them before running.

## [2.2.0] - 2026-11-29

In response to the ClawHub security audit of 2.1.1.

### Changed
- **The live ACP probe is opt-in.** `PROBE` now defaults to `0`, so a plain
  `bash triage.sh` is read-only as advertised: it changes nothing and sends no
  prompt. `PROBE=1` runs the probe (one short ACP session, one test prompt, one
  model turn). SKILL.md tells the agent to offer it only when the read-only run
  is inconclusive and to run it only after the operator agrees. If you relied on
  the probe running by default, set `PROBE=1`.
- The docs no longer call the probe an isolated session. It uses the same
  `openclaw` binary as the R1, and with the multi-agent wrapper that means the
  R1's session key: the test prompt and reply appear in the R1 agent's history.
  The consent text in SKILL.md says so.
- SKILL.md: the agent only diagnoses. It reports fixes (restarts, re-registering,
  installing the unit or the wrapper, anything with `sudo`) to the operator and
  never runs them itself.
- SKILL.md declares the capabilities the script uses (`permissions: ["shell", "env"]`).
- Links to the `contrib/` helpers point to GitHub, since the ClawHub package
  does not include them. README.md and CHANGELOG.md are left out of the ClawHub
  package too (operator documentation, not used at runtime).

### Fixed
- The "no live session" verdict said "ACP probe OK" whenever the probe had not
  run (`PROBE_OK` was -1, which `${PROBE_OK:+...}` treats as set).

### Added
- Offline tests with stubbed commands: `bash tests/test_triage.sh`.

## [2.1.1] - 2026-11-29

### Fixed
- **SKILL.md pointed the agent at `{skill_dir}/triage.sh`.** OpenClaw's placeholder is `{baseDir}`, so a copy installed anywhere other than `~/r1-triage` (for example from ClawHub) could not find the script.

### Added
- OpenClaw metadata in SKILL.md: Linux only; needs `bash`, `systemctl`, `pgrep` and `python3`; the optional settings (`PROBE`, `PROBE_TIMEOUT`, `OPENCLAW_BIN`, `RABBIT_DIR`, `IDLE_OK_SECONDS`, `LIVE_MAX_AGE`) declared as `envVars`; `allowed-tools: ["exec"]`; the homepage.
- `.clawhubignore`: the ClawHub package leaves out `contrib/` and `LICENSE` (ClawHub publishes every skill as MIT-0). SKILL.md and the fix hints printed by the script now point to `contrib/` on GitHub.

## [2.1.0] - 2026-11-12

Tested against OpenClaw 2026.9.4, rabbit-agent 0.1.17, rabbitOS 2.3.

### Fixed
- **Check 1c advised re-registering the node when the agent was simply stopped.** The hint now distinguishes "running but not registered" from "not running at all", and drops to INFO in the latter case.
- **Check 1b reported a crash loop as healthy.** It printed the unit state inside an `[OK]` line, so a looping agent read as `[OK] rabbit-agent is a systemd user unit (activating)`. `activating` is now a FAIL and overrides check 1, because `pgrep` intermittently catches a process mid-restart and wrongly reports the agent as running. A real two-day outage passed this check unnoticed.

### Added
- **Check 1d: read the agent's own log when it is down.** A crash-looping agent never writes `runtime/rabbit-agent.status.json`, so check 1c sees nothing and the cause - sitting in plain text in `logs/agent.log` - was never surfaced. The last `error` line from the final 200 log lines is now printed, and `No connection info` is special-cased with the exact `rabbit-agent register --token=` fix. That is the failure a self-update can cause: the agent starts, finds no pairing, exits **0**, and systemd restarts it forever. Nothing looks wrong from the outside.

## [2.0.0] — 2026-09-04

Tested against OpenClaw 2026.8.2, rabbit-agent 0.1.10, rabbitOS 2.3.

### Added
- **Live ACP probe** (check 5): `initialize → session/new → session/prompt` through the same binary the rabbit-agent uses. Proves bridge + gateway + model end to end, independently of Rabbit's cloud. Costs one short model turn; `PROBE=0` skips it, `PROBE_TIMEOUT` (default 60 s) bounds it.
- **Multi-agent ownership check** (check 4). OpenClaw 2026.8.x refuses prompts on the bridge's default unscoped session key (`acp-bridge:<uuid>`) when more than one agent is configured — *"session key has no explicit owner"*. Every previous check passed in that state while the R1 showed "listening…" and nothing else. The script now detects >1 agent without an agent-scoped `--session` in the wrapper, and the probe maps that exact error to the fix.
- **Supervision check** (check 1b): warns when rabbit-agent is neither a systemd user unit nor restarted by an `@reboot` crontab line. The installer starts the agent with `nohup` and does not always write the crontab entry; an unsupervised agent silently dies at the next reboot.
- **Cloud link check** (check 1c) from `runtime/rabbit-agent.status.json` (`status`, `version`).
- **Orphaned-session detection**: if the gateway's start time is newer than the live session's creation, the verdict is "ORPHANED SESSION — reboot the R1" (README item 5, now automated).
- Duplicate-process warning when a `nohup` copy and a systemd copy are both running.
- `contrib/rabbit-agent.service` — systemd user unit (`Restart=always`, `/usr/local/bin` first on `PATH`, survives the agent's self-updates).
- `contrib/openclaw-wrapper.sh` — the `/usr/local/bin/openclaw` wrapper that scopes R1 sessions to one agent by calling the OpenClaw entry file directly (no name-based re-entry).
- On-device recovery steps in the verdicts updated to Rabbit's documented flow: swipe to the OpenClaw page → *click to refresh*; rabbithole → settings → nodes → remove / register node.

### Changed
- **Job discovery**: rabbit-agent ≥ 0.1.10 deletes finished jobs on detach, so "newest job directory" can be weeks old. Only a job without an `exit` file counts as live; otherwise the last `BackgroundJob 'openclaw-session…'` event from `logs/agent.log` is reported with its timestamp.
- `OPENCLAW_BIN` now defaults to `/usr/local/bin/openclaw` when present — that is what the agent's minimal `PATH` resolves — falling back to `command -v openclaw`.
- Version no longer read only from the process command line; falls back to `current.json`.
- Verdict line adds a count of warnings so a "RABBIT-SIDE" verdict still surfaces server hygiene issues.

### Fixed
- "no live session" false negatives on 0.1.10 (stale directories from weeks earlier were reported as the newest job).
- Pre-0.1.10 job directories with an empty `exit` file were treated as live sessions and could trigger a false ORPHANED verdict; a job is now live only with recent stdout activity (`LIVE_MAX_AGE`, default 6 h). Stale ones are counted and reported as safe to delete.
- Agent count read from `openclaw agents list --json` (the text listing was over-counted).

### Notes for operators
- After **any** `openclaw gateway restart`, reboot the R1 before its next use; the cloud keeps the orphaned session and forwards nothing into the new one.
- Never write through `/usr/local/bin/openclaw` with `tee`/`>` while it is a **symlink**: it writes into OpenClaw's real entry file. Remove the link, then create the wrapper as a regular file. (Restore, if it happens: `npm pack openclaw@<version>` and copy `package/openclaw.mjs` back.)
- `acp.defaultAgent` in OpenClaw's config applies to ACP *runtime* spawns, not to the bridge; it does not fix the ownership refusal.

## [1.0.0] — 2026-08-06

Initial release. Checks: rabbit-agent process, `openclaw` CLI resolvable from a minimal `PATH`, gateway health, live ACP session age; verdicts SERVER-SIDE / CHAIN HEALTHY / RABBIT-SIDE. Tested against OpenClaw 2026.7.1, rabbit-agent 0.1.3, rabbitOS 2.3.
