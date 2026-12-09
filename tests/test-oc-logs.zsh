#!/usr/bin/env zsh
# =============================================================================
# test-oc-logs.zsh - Offline checks for oc-logs
#
# Covers the 20261203-oc-logs PGF:
#   1. help, usage, and argument errors
#   2. env override wins, newest mtime wins, XDG config outranks data/state
#   3. other users' homes are probed; -p selects the port file
#   4. default is 100 lines with no follow; -f and -n change it; -v probes
#   5. journal (user and system), Docker, and CLI fallbacks in order
#   6. unreadable files use sudo -n only; no logs found exits 1
#   7. the opencode target and its alias still work
# =============================================================================

PASS=0
FAIL=0

ok () {
    PASS=$((PASS+1))
    echo "  [PASS] $1"
}
fail () {
    FAIL=$((FAIL+1))
    echo "  [FAIL] $1"
}

ZSHBOP_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export ZSHBOP_ROOT

FIXTURE_DIR=$(mktemp -d)
export FIXTURE_DIR
CALL_LOG="$FIXTURE_DIR/calls.log"
export CALL_LOG
: > "$CALL_LOG"
trap 'rm -rf "$FIXTURE_DIR"' EXIT

# -- Quiet helpers; _debug records verbose probes in the call log
_debug () { print -r -- "DBG $*" >> "$CALL_LOG"; }
_loading () { :; }
_loading2 () { :; }
_loading3 () { :; }
_loading4 () { :; }
_success () { :; }
_warning () { :; }
_error () { :; }
_log () { :; }
typeset -gA help_files help_logs

# -- Executable stubs on PATH so the implementation's command probes see them
mkdir -p "$FIXTURE_DIR/bin"
cat > "$FIXTURE_DIR/bin/tail" <<EOF
#!/bin/sh
printf 'tail' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
exit "\${TAIL_RC:-0}"
EOF
cat > "$FIXTURE_DIR/bin/journalctl" <<EOF
#!/bin/sh
printf 'journalctl' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
exit "\${JOURNAL_RC:-0}"
EOF
cat > "$FIXTURE_DIR/bin/systemctl" <<EOF
#!/bin/sh
printf 'systemctl' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
if [ "\$1 \$2" = "--user list-unit-files" ]; then
    [ "\${UNIT_SCOPE:-none}" = user ] && printf 'openchamber.service enabled\n'
elif [ "\$1" = "list-unit-files" ]; then
    [ "\${UNIT_SCOPE:-none}" = system ] && printf 'openchamber.service enabled\n'
fi
exit 0
EOF
cat > "$FIXTURE_DIR/bin/docker" <<EOF
#!/bin/sh
printf 'docker' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
if [ "\$1" = ps ]; then
    [ "\${DOCKER_FOUND:-0}" = 1 ] && printf 'openchamber-app\n'
fi
exit "\${DOCKER_RC:-0}"
EOF
cat > "$FIXTURE_DIR/bin/sudo" <<EOF
#!/bin/sh
printf 'sudo' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
[ "\$1" = -n ] || printf 'BAD_SUDO\n' >> "$CALL_LOG"
exit "\${SUDO_RC:-0}"
EOF
cat > "$FIXTURE_DIR/bin/openchamber" <<EOF
#!/bin/sh
printf 'openchamber' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
exit 0
EOF
cat > "$FIXTURE_DIR/bin/opencode" <<EOF
#!/bin/sh
printf 'opencode' >> "$CALL_LOG"
for a in "\$@"; do printf ' <%s>' "\$a" >> "$CALL_LOG"; done
printf '\n' >> "$CALL_LOG"
if [ "\$1" = debug ] && [ "\$2" = paths ]; then
    printf 'log\t%s\n' "\${OC_DEBUG_DIR:-}"
fi
exit 0
EOF
chmod +x "$FIXTURE_DIR"/bin/*
PATH="$FIXTURE_DIR/bin:$PATH"
export PATH
rehash

source "$ZSHBOP_ROOT/cmds/cmds-logs.zsh" 2>/dev/null

BASE="$FIXTURE_DIR/logs"
mkdir -p "$BASE/env" "$BASE/config/openchamber/logs" "$BASE/data/openchamber/logs" \
    "$BASE/state/openchamber/logs" "$BASE/emptyhome" "$BASE/homes-empty" \
    "$BASE/homes-with/alice/.config/openchamber/logs" \
    "$BASE/homes-with/bob/.local/share/openchamber/logs" \
    "$BASE/port" "$BASE/oc-debug" "$BASE/unreadable"

reset_env () {
    unset OCLOGS_DIR OPENCHAMBER_LOG_DIR OCLOGS_HOMES OC_DEBUG_DIR
    unset UNIT_SCOPE DOCKER_FOUND TAIL_RC JOURNAL_RC SUDO_RC
    export HOME="$BASE/emptyhome"
    export XDG_CONFIG_HOME="$BASE/no-config"
    export XDG_DATA_HOME="$BASE/no-data"
    export XDG_STATE_HOME="$BASE/no-state"
    export OCLOGS_HOMES="$BASE/homes-empty"
    : > "$CALL_LOG"
}

# ---------------------------------------------------------------
echo "=== Scenario 1: help and usage errors ==="
reset_env
out=$(oc-logs --help 2>"$FIXTURE_DIR/err")
rc=$?
if (( rc == 0 )) && [[ "$out" == 'usage: oc-logs '* ]]; then
    ok "--help prints usage and exits 0"
else
    fail "--help did not print usage"
fi
if [[ ! -s "$CALL_LOG" ]]; then
    ok "--help makes no external calls"
else
    fail "--help made external calls"
fi
oc-logs bogus 2>"$FIXTURE_DIR/err"
rc=$?
if (( rc == 1 )) && grep -q 'usage: oc-logs' "$FIXTURE_DIR/err"; then
    ok "unknown target exits 1 with usage"
else
    fail "unknown target was not rejected"
fi
oc-logs -n 0 2>"$FIXTURE_DIR/err"
rc=$?
if (( rc == 1 )) && grep -q 'positive integer' "$FIXTURE_DIR/err"; then
    ok "non-positive --lines exits 1"
else
    fail "non-positive --lines was not rejected"
fi
oc-logs -p 12 opencode 2>"$FIXTURE_DIR/err"
rc=$?
if (( rc == 1 )) && grep -q 'openchamber only' "$FIXTURE_DIR/err"; then
    ok "--port is rejected for the opencode target"
else
    fail "--port should be openchamber-only"
fi

# ---------------------------------------------------------------
echo "=== Scenario 2: env override, newest mtime, 100 lines ==="
reset_env
printf 'old\n' > "$BASE/env/old.log"
printf 'new\n' > "$BASE/env/new.log"
touch -t 202001010000 "$BASE/env/old.log"
touch -t 202201010000 "$BASE/env/new.log"
export OCLOGS_DIR="$BASE/env"
out=$(oc-logs 2>"$FIXTURE_DIR/err")
rc=$?
if (( rc == 0 )) && grep -F -q -- "tail <-n> <100> <--> <$BASE/env/new.log>" "$CALL_LOG"; then
    ok "env override wins and newest log is selected"
else
    fail "env override/newest selection failed"
fi
if grep -F -q -- "==> $BASE/env/new.log" <<<"$out"; then
    ok "resolved path is printed"
else
    fail "resolved path is missing"
fi
if ! grep -F -q -- '<-F>' "$CALL_LOG"; then
    ok "default does not follow"
else
    fail "default unexpectedly followed"
fi

# ---------------------------------------------------------------
echo "=== Scenario 3: XDG config outranks data and state ==="
reset_env
printf 'config\n' > "$BASE/config/openchamber/logs/c.log"
printf 'data\n' > "$BASE/data/openchamber/logs/d.log"
printf 'state\n' > "$BASE/state/openchamber/logs/s.log"
export XDG_CONFIG_HOME="$BASE/config" XDG_DATA_HOME="$BASE/data" XDG_STATE_HOME="$BASE/state"
out=$(oc-logs 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <100> <--> <$BASE/config/openchamber/logs/c.log>" "$CALL_LOG"; then
    ok "XDG config log is found before data/state"
else
    fail "XDG ordering failed"
fi

# ---------------------------------------------------------------
echo "=== Scenario 4: other users' homes are probed ==="
reset_env
printf 'alice\n' > "$BASE/homes-with/alice/.config/openchamber/logs/alice.log"
printf 'bob\n' > "$BASE/homes-with/bob/.local/share/openchamber/logs/bob.log"
export OCLOGS_HOMES="$BASE/homes-with/alice:$BASE/homes-with/bob"
out=$(oc-logs 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <100> <--> <$BASE/homes-with/alice/.config/openchamber/logs/alice.log>" "$CALL_LOG"; then
    ok "logs under other homes are discovered"
else
    fail "other homes were not probed"
fi

# ---------------------------------------------------------------
echo "=== Scenario 5: port selection ==="
reset_env
printf 'port\n' > "$BASE/port/openchamber-8420.log"
printf 'other\n' > "$BASE/port/openchamber-9000.log"
touch -t 202001010000 "$BASE/port/openchamber-8420.log"
touch -t 202201010000 "$BASE/port/openchamber-9000.log"
export OCLOGS_DIR="$BASE/port"
out=$(oc-logs -p 8420 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <100> <--> <$BASE/port/openchamber-8420.log>" "$CALL_LOG" \
    && ! grep -F -q -- 'openchamber-9000.log>' "$CALL_LOG"; then
    ok "-p selects the requested port file"
else
    fail "-p did not select the port file"
fi
reset_env
export OCLOGS_DIR="$BASE/port"
oc-logs -p 9999 2>"$FIXTURE_DIR/err"
rc=$?
if (( rc == 1 )) && grep -q 'no openchamber-9999.log found' "$FIXTURE_DIR/err"; then
    ok "missing port file exits 1 with a clear error"
else
    fail "missing port file was not reported"
fi

# ---------------------------------------------------------------
echo "=== Scenario 6: follow, line count, verbose ==="
reset_env
export OCLOGS_DIR="$BASE/env"
out=$(oc-logs -f -n 25 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <25> <-F> <--> <$BASE/env/new.log>" "$CALL_LOG"; then
    ok "-f follows and -n overrides the line count"
else
    fail "-f/-n were not applied"
fi
reset_env
export OCLOGS_DIR="$BASE/env"
out=$(oc-logs -v 2>"$FIXTURE_DIR/err")
if grep -F -q -- "DBG oc-logs: probing $BASE/env" "$CALL_LOG"; then
    ok "-v reports each probed directory"
else
    fail "-v did not report probes"
fi

# ---------------------------------------------------------------
echo "=== Scenario 7: journal fallbacks ==="
reset_env
export UNIT_SCOPE=user
out=$(oc-logs 2>"$FIXTURE_DIR/err")
rc=$?
if (( rc == 0 )) && grep -F -q -- 'journalctl <--user> <-u> <openchamber> <-n> <100>' "$CALL_LOG"; then
    ok "user journal fallback passes --user"
else
    fail "user journal fallback failed"
fi
if grep -q -- '==> journalctl --user -u openchamber' <<<"$out"; then
    ok "user journal source is printed"
else
    fail "user journal source is missing"
fi
reset_env
export UNIT_SCOPE=system
export JOURNAL_RC=1
out=$(oc-logs 2>"$FIXTURE_DIR/err")
rc=$?
if (( rc == 0 )) && grep -F -q -- 'sudo <-n> <journalctl> <-u> <openchamber> <-n> <100>' "$CALL_LOG"; then
    ok "system journal falls back to sudo -n"
else
    fail "system journal sudo fallback failed"
fi
if ! grep -q BAD_SUDO "$CALL_LOG"; then
    ok "no interactive sudo was attempted"
else
    fail "interactive sudo was attempted"
fi

# ---------------------------------------------------------------
echo "=== Scenario 8: Docker and CLI fallbacks ==="
reset_env
export DOCKER_FOUND=1
out=$(oc-logs 2>"$FIXTURE_DIR/err")
if grep -F -q -- 'docker <logs> <-n> <100> <openchamber-app>' "$CALL_LOG"; then
    ok "Docker fallback tails the matching container"
else
    fail "Docker fallback failed"
fi
reset_env
out=$(oc-logs -f 2>"$FIXTURE_DIR/err")
rc=$?
if (( rc == 0 )) && grep -F -q -- 'openchamber <logs>' "$CALL_LOG"; then
    ok "CLI fallback is used in follow mode"
else
    fail "CLI follow fallback failed"
fi
reset_env
oc-logs 2>"$FIXTURE_DIR/err"
rc=$?
if (( rc == 1 )) && grep -q 'no openchamber logs found' "$FIXTURE_DIR/err" \
    && ! grep -F -q -- 'openchamber <logs>' "$CALL_LOG"; then
    ok "no logs exits 1 without invoking the follow-only CLI"
else
    fail "no-logs path failed"
fi
if grep -q 'sudo find / -path' "$FIXTURE_DIR/err"; then
    ok "no-logs path prints the find hint"
else
    fail "no-logs path omitted the find hint"
fi

# ---------------------------------------------------------------
echo "=== Scenario 9: unreadable log uses sudo -n only ==="
if (( EUID != 0 )); then
    printf 'locked\n' > "$BASE/unreadable/locked.log"
    chmod 000 "$BASE/unreadable/locked.log"
    reset_env
    export OCLOGS_DIR="$BASE/unreadable"
    out=$(oc-logs 2>"$FIXTURE_DIR/err")
    rc=$?
    if (( rc == 0 )) && grep -F -q -- "sudo <-n> <tail> <-n> <100> <--> <$BASE/unreadable/locked.log>" "$CALL_LOG"; then
        ok "unreadable log retries with sudo -n"
    else
        fail "unreadable log did not use sudo -n"
    fi
    reset_env
    export OCLOGS_DIR="$BASE/unreadable"
    export SUDO_RC=1
    out=$(oc-logs 2>"$FIXTURE_DIR/err")
    rc=$?
    if (( rc == 1 )) && grep -q 'cannot read' "$FIXTURE_DIR/err" && ! grep -q BAD_SUDO "$CALL_LOG"; then
        ok "password-requiring sudo errors instead of hanging"
    else
        fail "sudo failure was not handled"
    fi
    chmod 644 "$BASE/unreadable/locked.log"
else
    echo "  [SKIP] unreadable-file checks (running as root)"
fi

# ---------------------------------------------------------------
echo "=== Scenario 10: opencode target and aliases ==="
reset_env
printf 'oc\n' > "$BASE/oc-debug/x.log"
export OC_DEBUG_DIR="$BASE/oc-debug"
out=$(oc-logs oc 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <100> <--> <$BASE/oc-debug/x.log>" "$CALL_LOG"; then
    ok "opencode target uses the debug-paths log dir"
else
    fail "opencode target discovery failed"
fi
reset_env
export OCLOGS_DIR="$BASE/env"
out=$(oc-logs ch 2>"$FIXTURE_DIR/err")
if grep -F -q -- "tail <-n> <100> <--> <$BASE/env/new.log>" "$CALL_LOG"; then
    ok "ch alias maps to openchamber"
else
    fail "ch alias failed"
fi

echo "Results: $PASS passed, $FAIL failed"
(( FAIL == 0 )) || exit 1
