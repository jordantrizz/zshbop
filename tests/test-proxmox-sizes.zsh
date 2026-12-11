#!/usr/bin/env zsh
# =============================================================================
# test-proxmox-sizes.zsh - Offline checks for proxmox -memory and -disksize
#
# Covers _proxmox_mem_gb2mb / _proxmox_disk_gb2mb in cmds/cmds-proxmox-bin.zsh:
#   1. a plain number is GB, G/GB/g/gb are GB, M/MB pass through, T/TB is disk only
#   2. decimals work for G and T (1.5G = 1536)
#   3. bad values (28X, empty, -4, 0, 1.5M) fail with a message on stderr only
#   4. proxmox createvm stops on a bad value before packages or a VM ID
# =============================================================================

PASS=0
FAIL=0
ok () { PASS=$((PASS+1)); echo "  [PASS] $1"; }
fail () { FAIL=$((FAIL+1)); echo "  [FAIL] $1"; }

ZSHBOP_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export ZSHBOP_ROOT

# -- Stand-ins for the zshbop core
CALLS=()
_debugf () { : }
_debug_all () { : }
_loading () { : }
_loading2 () { : }
_loading3 () { : }
_error () { echo "[ERROR] $*" }

source "$ZSHBOP_ROOT/cmds/cmds-proxmox-bin.zsh" || { echo "FAIL: could not source"; exit 1 }

# -- Stub out everything that touches the host, after sourcing so the stubs win
_require_pkg () { CALLS+=(require_pkg) }
_proxmox_getid () { CALLS+=(getid) }
_proxmox_check () { CALLS+=(check); return 0 }
_proxmox_createvm () { CALLS+=(createvm) }
_proxmox_resolve_os () { echo "$1" }

# -- conversion: function value expected-stdout
check_ok () {
    local FN="$1" IN="$2" WANT="$3" OUT ERR RC
    OUT=$($FN "$IN" 2>/dev/null); RC=$?
    ERR=$($FN "$IN" 2>&1 >/dev/null)
    if [[ $RC -eq 0 && $OUT == "$WANT" && -z $ERR ]]; then
        ok "$FN '$IN' -> $OUT"
    else
        fail "$FN '$IN' -> rc=$RC out='$OUT' err='$ERR' (want $WANT)"
    fi
}
check_bad () {
    local FN="$1" IN="$2" OUT ERR RC
    OUT=$($FN "$IN" 2>/dev/null); RC=$?
    ERR=$($FN "$IN" 2>&1 >/dev/null)
    if [[ $RC -ne 0 && -z $OUT && -n $ERR ]]; then
        ok "$FN '$IN' rejected: $ERR"
    else
        fail "$FN '$IN' -> rc=$RC out='$OUT' err='$ERR' (want rejection)"
    fi
}

echo "== memory"
check_ok _proxmox_mem_gb2mb 28 28672
check_ok _proxmox_mem_gb2mb 28G 28672
check_ok _proxmox_mem_gb2mb 28g 28672
check_ok _proxmox_mem_gb2mb 28GB 28672
check_ok _proxmox_mem_gb2mb 28gb 28672
check_ok _proxmox_mem_gb2mb 2048M 2048
check_ok _proxmox_mem_gb2mb 2048mb 2048
check_ok _proxmox_mem_gb2mb 1.5G 1536
check_ok _proxmox_mem_gb2mb 0.5 512
check_bad _proxmox_mem_gb2mb 28X
check_bad _proxmox_mem_gb2mb ""
check_bad _proxmox_mem_gb2mb -4
check_bad _proxmox_mem_gb2mb 0
check_bad _proxmox_mem_gb2mb 1.5M
check_bad _proxmox_mem_gb2mb 1T

echo "== disk"
check_ok _proxmox_disk_gb2mb 200 204800
check_ok _proxmox_disk_gb2mb 200G 204800
check_ok _proxmox_disk_gb2mb 200gb 204800
check_ok _proxmox_disk_gb2mb 51200M 51200
check_ok _proxmox_disk_gb2mb 1T 1048576
check_ok _proxmox_disk_gb2mb 1TB 1048576
check_ok _proxmox_disk_gb2mb 1.5T 1572864
check_bad _proxmox_disk_gb2mb 28X
check_bad _proxmox_disk_gb2mb ""
check_bad _proxmox_disk_gb2mb -4
check_bad _proxmox_disk_gb2mb 200G1

echo "== createvm aborts before packages or VM ID"
check_abort () {
    local OUT RC
    CALLS=()
    OUT=$(proxmox_init createvm "$@" 2>&1; echo "RC=$? CALLS=${CALLS[*]}")
    RC=${${OUT##*RC=}%% *}
    if [[ $RC -ne 0 && $OUT == *"CALLS="(#e) ]]; then
        ok "createvm $* stopped (rc=$RC, no calls)"
    else
        fail "createvm $* -> $OUT"
    fi
}
setopt extended_glob
check_abort -name vm.example.com -memory 28X -disksize 200G
check_abort -name vm.example.com -memory 28G -disksize 200X
check_abort -name vm.example.com -memory -4
check_abort -name vm.example.com -memory ""

CALLS=()
OUT=$(proxmox_init createvm -name vm.example.com -cpu 6 -memory 28G -disksize 200G -os noble 2>&1; echo "CALLS=${CALLS[*]}")
if [[ $OUT == *"CALLS=require_pkg getid check createvm" ]]; then
    ok "createvm with valid 28G/200G reaches getid and createvm"
else
    fail "valid createvm -> $OUT"
fi
(
    proxmox_init createvm -name vm.example.com -memory 28G -disksize 200G >/dev/null 2>&1
    [[ $MEM == 28672 && $DISKSIZE == 204800 ]]
) && ok "MEM=28672 DISKSIZE=204800 after parsing" || fail "MEM/DISKSIZE not converted"

echo ""
echo "Passed: $PASS  Failed: $FAIL"
(( FAIL == 0 ))
