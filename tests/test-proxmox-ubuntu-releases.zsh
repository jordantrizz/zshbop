#!/usr/bin/env zsh
# ==============================================
# -- test-proxmox-ubuntu-releases - checks the Ubuntu release list and the
# -- cloud image checksum handling in cmds/cmds-proxmox-bin.zsh (no network)
# ==============================================
SCRIPT_DIR=${0:A:h}
SRC="$SCRIPT_DIR/../cmds/cmds-proxmox-bin.zsh"
typeset -i PASS=0 FAIL=0
ok()   { (( PASS++ )); print -- "ok   $1" }
fail() { (( FAIL++ )); print -- "FAIL $1" }

_loading2(){ :; }; _loading3(){ :; }; _loading4(){ :; }; _debugf(){ :; }
_warning(){ :; }; _error(){ print -- "$*" >&2 }
_if_marray(){ local v=$1 n=$2; MARRAY_VALID=1; (( ${${(P)n}[(Ie)$v]} )) && MARRAY_VALID=0 }
source <(sed -n '/^typeset -ga PROXMOX_UBUNTU_RELEASES/,/^# -- _proxmox_generate_ip/p' "$SRC")
source <(sed -n '/^function _proxmox_resolve_os/,/^}/p' "$SRC")

[[ ${PROXMOX_UBUNTU_RELEASES[1]} == resolute ]] && ok "resolute is first" || fail "resolute is first"
(( ${PROXMOX_UBUNTU_RELEASES[(Ie)noble]} )) && ok "noble still accepted" || fail "noble still accepted"

TMP=$(mktemp -d); TEMP_DIR=$TMP
IMG=resolute-server-cloudimg-amd64.img
print "image-bytes" > "$TMP/src.img"
GOOD=$(sha256sum "$TMP/src.img" | awk '{print $1}')
typeset -g DOWNLOADS=0 SUMS_MODE=sha256
curl () {
    local url=${@[-1]} out i
    for (( i=1; i<=$#; i++ )); do [[ ${@[i]} == --output ]] && out=${@[i+1]}; done
    case $url in
        */SHA256SUMS) [[ $SUMS_MODE == sha256 ]] && print -- "$GOOD *$IMG" || return 22 ;;
        */MD5SUMS) [[ $SUMS_MODE == md5 ]] && print -- "$(md5sum "$TMP/src.img" | awk '{print $1}')  $IMG" || return 22 ;;
        *.img) (( DOWNLOADS++ )); cp "$TMP/src.img" "$out" ;;
        */current/) [[ $url == *resolute* ]] && return 22 || return 0 ;;
    esac
}

[[ $(_proxmox_image_checksum resolute $IMG) == "sha256 $GOOD" ]] && ok "sha256 checksum read" || fail "sha256 checksum read"
SUMS_MODE=md5
[[ $(_proxmox_image_checksum resolute $IMG) == md5\ * ]] && ok "falls back to md5" || fail "falls back to md5"
SUMS_MODE=sha256

_proxmox_download_cloudimage bogus 2>/dev/null; (( $? == 1 )) && ok "unknown os rejected" || fail "unknown os rejected"

DOWNLOADS=0; rm -f "$TMP/$IMG"
_proxmox_download_cloudimage resolute >/dev/null 2>&1; rc=$?
(( rc == 0 && DOWNLOADS == 1 )) && ok "fresh download verified" || fail "fresh download verified (rc=$rc dl=$DOWNLOADS)"

DOWNLOADS=0
_proxmox_download_cloudimage resolute >/dev/null 2>&1; rc=$?
(( rc == 0 && DOWNLOADS == 0 )) && ok "cached image reused" || fail "cached image reused (rc=$rc dl=$DOWNLOADS)"

print "corrupt" > "$TMP/$IMG"; DOWNLOADS=0
_proxmox_download_cloudimage resolute >/dev/null 2>&1; rc=$?
(( rc == 0 && DOWNLOADS == 1 )) && ok "bad cache re-downloaded" || fail "bad cache re-downloaded (rc=$rc dl=$DOWNLOADS)"

GOOD=0000; DOWNLOADS=0
_proxmox_download_cloudimage resolute >/dev/null 2>&1; rc=$?
(( rc == 1 )) && ok "checksum mismatch stops build" || fail "checksum mismatch stops build (rc=$rc)"

[[ $(_proxmox_resolve_os latest 2>/dev/null) == noble ]] && ok "latest falls back cleanly (no leaked output)" || fail "latest falls back cleanly: '$(_proxmox_resolve_os latest 2>/dev/null)'"
[[ $(_proxmox_resolve_os jammy) == jammy ]] && ok "explicit os passes through" || fail "explicit os passes through"

rm -rf "$TMP"
print -- "\n$PASS passed, $FAIL failed"
(( FAIL == 0 ))
