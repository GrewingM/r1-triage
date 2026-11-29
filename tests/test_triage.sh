#!/usr/bin/env bash
# Offline tests for triage.sh. Every external command it uses is a stub that logs its argv,
# so nothing touches a real rabbit-agent, gateway or model.
#   bash tests/test_triage.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILED=0
check() { if eval "$2"; then PASS=$((PASS+1)); echo "ok   - $1"; else FAILED=$((FAILED+1)); echo "FAIL - $1"; fi; }

# The script as bash sees it on Linux (a Windows checkout may have CRLF line ends).
tr -d '\r' < "$ROOT/triage.sh" > "$WORK/triage.sh"

mkdir -p "$WORK/bin" "$WORK/rabbit/logs"
LOG="$WORK/calls.log"; : > "$LOG"
cat > "$WORK/bin/pgrep" <<EOF
#!/usr/bin/env bash
echo "pgrep \$*" >> "$LOG"
case "\$1" in -fc) echo 1 ;; -af) echo "123 /x/versions/v0.1.17/rabbit-agent run" ;; esac
exit 0
EOF
cat > "$WORK/bin/systemctl" <<EOF
#!/usr/bin/env bash
echo "systemctl \$*" >> "$LOG"
exit 1
EOF
cat > "$WORK/bin/crontab" <<EOF
#!/usr/bin/env bash
echo "crontab \$*" >> "$LOG"
echo "@reboot ~/.rabbit-agent/bin/rabbit-agent run"
EOF
# Fake openclaw: answers the read-only queries and, for `acp`, a minimal JSON-RPC exchange.
cat > "$WORK/bin/openclaw" <<EOF
#!/usr/bin/env bash
echo "openclaw \$*" >> "$LOG"
case "\$1" in
  --version) echo "openclaw 2026.9.4" ;;
  gateway) echo "Gateway OK" ;;
  agents) echo "[]" ;;
  acp)
    while IFS= read -r l; do
      case "\$l" in
        *'"id": 1'*) echo '{"jsonrpc":"2.0","id":1,"result":{}}' ;;
        *'"id": 2'*) echo '{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s1"}}' ;;
        *'"id": 3'*) echo '{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}' ;;
      esac
    done ;;
esac
EOF
chmod +x "$WORK"/bin/*

run() { env PATH="$WORK/bin:$PATH" RABBIT_DIR="$WORK/rabbit" OPENCLAW_BIN="$WORK/bin/openclaw" \
        PROBE_TIMEOUT=5 "$@" bash "$WORK/triage.sh" 2>&1; }

# 1. Default run is read-only: no ACP session, no prompt.
: > "$LOG"
OUT=$(run)
check "default run never starts 'openclaw acp'" '! grep -q "^openclaw acp" "$LOG"'
check "default run says the probe was not run" 'grep -q "ACP probe not run (read-only default)" <<<"$OUT"'
check "default run prints a verdict" 'grep -q "^VERDICT:" <<<"$OUT"'
check "verdict does not claim a probe that did not run" '! grep -q "ACP probe OK" <<<"$OUT"'
check "default run only uses read-only openclaw subcommands" \
  '! grep -vE "^openclaw (--version|gateway health|agents list( --json)?)$" <(grep "^openclaw" "$LOG") | grep -q .'
check "PROBE unset in env still means read-only" '! grep -q "ACP probe:" <<<"$OUT"'

# 2. PROBE=1 opts in to the live probe.
: > "$LOG"
OUT=$(run PROBE=1)
check "PROBE=1 runs the ACP probe" 'grep -q "ACP probe:" <<<"$OUT"'
if grep -q "^openclaw acp" "$LOG"; then
  # Where python3 can exec the stub (Linux), the whole exchange runs.
  check "PROBE=1 probe answers through the fake gateway" 'grep -q "\[OK\]   ACP probe: prompt answered" <<<"$OUT"'
fi

# 3. Explicit PROBE=0 stays read-only.
: > "$LOG"
OUT=$(run PROBE=0)
check "PROBE=0 never starts 'openclaw acp'" '! grep -q "^openclaw acp" "$LOG"'
check "server checks pass, no session: RABBIT-SIDE verdict" 'grep -q "^VERDICT: RABBIT-SIDE — no live session" <<<"$OUT"'
check "RABBIT-SIDE verdict without the probe does not say 'ACP probe OK'" '! grep -q "ACP probe OK" <<<"$OUT"'

# 4. Script and SKILL.md agree on version and on the opt-in.
V_SH=$(grep -oE '^VERSION="[^"]+"' "$WORK/triage.sh" | cut -d'"' -f2)
V_MD=$(tr -d '\r' < "$ROOT/SKILL.md" | grep -oE '^version: .*' | cut -d' ' -f2)
check "triage.sh and SKILL.md versions match ($V_SH / $V_MD)" '[ "$V_SH" = "$V_MD" ]'
check "CHANGELOG has an entry for $V_SH" 'grep -q "^## \[$V_SH\]" "$ROOT/CHANGELOG.md"'
check "SKILL.md asks for the operator's OK before PROBE=1" 'grep -q "only after the operator agrees" "$ROOT/SKILL.md"'
check "SKILL.md tells the agent not to run fixes itself" 'grep -q "This skill only diagnoses" "$ROOT/SKILL.md"'

echo "# $PASS passed, $FAILED failed"
[ "$FAILED" = 0 ]
