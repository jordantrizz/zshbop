#!/usr/bin/env zsh
# =============================================================================
# test-genpass.zsh - Offline checks for the genpass encodings
#
# Covers the hex, base64 and base64url types added to cmds/cmds-passwords.zsh:
#   1. hex is 2 chars per byte, lowercase, and the same shape as 'openssl rand -hex'
#   2. base64 is standard alphabet, padded, unwrapped, and matches 'openssl rand -base64'
#   3. base64url is unpadded 'A-Za-z0-9-_' and decodes to the same bytes
#   4. every encoding round-trips: decode the value, re-encode it, expect the value back
#   5. the entropy label reports the requested bits, not the encoded length
#   6. bytes and count are validated, and errors go to stderr with a non-zero status
#   7. help, the genpass dispatcher and the untyped summary know the new types
# =============================================================================

PASS=0
FAIL=0

# -- pattern checks below use the extended glob operators (x##, [a-z]##)
setopt extended_glob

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
trap 'rm -rf "$FIXTURE_DIR"' EXIT
ERR="$FIXTURE_DIR/err"

# -- Quiet helpers; the source file expects these from the zshbop core
# -- _error is deliberately left undefined, so _genpass_error prints to stderr
_debug () { : }
_success () { : }
_warning () { : }
_log () { : }
_loading () { : }
typeset -gA help_files help_passwords

source "$ZSHBOP_ROOT/cmds/cmds-passwords.zsh" || {
    echo "FAIL: could not source cmds/cmds-passwords.zsh"
    exit 1
}

# -- A base64 codec, so a round-trip can prove the bit packing, not just the shape
typeset -a B64ENC B64DEC
if (( $+commands[openssl] )); then
    B64ENC=(openssl base64 -A)
    B64DEC=(openssl base64 -d -A)
elif (( $+commands[base64] )); then
    B64ENC=(base64 -w0)
    B64DEC=(base64 -d)
fi
(( $#B64ENC )) && ok "base64 codec available for round-trip checks (${B64ENC[1]})" \
               || fail "no base64 codec: round-trip checks cannot run"

# -- value - the password from a "<value> (<bits> bits)" output line
value () {
    print -r -- "${1%% *}"
}

# -- bits - the entropy label from a "<value> (<bits> bits)" output line
bits () {
    local -a fields=( ${=1} )
    print -r -- "${fields[2]:1}"
}

# -- b64_roundtrip - decode with the system codec, re-encode, print the result
b64_roundtrip () {
    local s=$1
    while (( ${#s} % 4 )); do s+='='; done
    print -rn -- "$s" | "${B64DEC[@]}" 2>/dev/null | "${B64ENC[@]}" 2>/dev/null
}

echo "-- hex"
out=$(genpass-hex 24)
v=$(value "$out")
if [[ ${#v} -eq 48 ]]; then
    ok "24 bytes give 48 hex characters"
else
    fail "24 bytes gave ${#v} hex characters, expected 48"
fi
if [[ $v == [0-9a-f]## ]]; then
    ok "hex uses only lowercase 0-9a-f"
else
    fail "hex used characters outside 0-9a-f: $v"
fi
if [[ $(bits "$out") == 192 ]]; then
    ok "24 bytes report 192 bits"
else
    fail "24 bytes reported $(bits "$out") bits, expected 192"
fi
v=$(value "$(genpass-hex)")
if [[ ${#v} -eq 64 && $(bits "$(genpass-hex)") == 256 ]]; then
    ok "the default is 32 bytes: 64 hex characters, 256 bits"
else
    fail "the default was not 32 bytes (${#v} chars)"
fi
if (( $+commands[openssl] )); then
    ref=$(value "$(openssl rand -hex 32)")
    if [[ ${#v} -eq ${#ref} ]]; then
        ok "the default matches 'openssl rand -hex 32' in length"
    else
        fail "the default (${#v}) does not match 'openssl rand -hex 32' (${#ref}) in length"
    fi
else
    echo "  [SKIP] openssl is not installed: no openssl comparison"
fi
out=( ${(f)"$(genpass hex 16 3)"} )
if [[ ${#out} -eq 3 ]] && [[ ${out[1]} != "${out[2]}" ]]; then
    ok "a count emits that many distinct values"
else
    fail "a count of 3 did not emit 3 distinct values"
fi

echo "-- base64"
v=$(value "$(genpass-base64 24)")
if [[ ${#v} -eq 32 && $v != *= ]]; then
    ok "24 bytes give 32 base64 characters with no padding"
else
    fail "24 bytes gave ${#v} characters ('$v')"
fi
v=$(value "$(genpass-base64 32)")
if [[ ${#v} -eq 44 && $v[-1] == '=' && $v[-2] != '=' ]]; then
    ok "32 bytes (2 over a group) give 44 characters ending in one '='"
else
    fail "32 bytes gave ${#v} characters ('$v')"
fi
v=$(value "$(genpass-base64 31)")
if [[ ${#v} -eq 44 && $v[-2,-1] == '==' ]]; then
    ok "31 bytes (1 over a group) give 44 characters ending in '=='"
else
    fail "31 bytes gave ${#v} characters ('$v')"
fi
v=$(value "$(genpass-base64 24)")
if [[ $v == [A-Za-z0-9+/]## ]]; then
    ok "base64 uses the standard A-Za-z0-9+/ alphabet"
else
    fail "base64 used characters outside the standard alphabet: $v"
fi
out=$(genpass-base64 24)
if [[ $(bits "$out") == 192 ]]; then
    ok "base64 reports the random bits, not the encoded length"
else
    fail "base64 reported $(bits "$out") bits, expected 192"
fi
v=$(value "$(genpass-base64 24)")
if [[ -n $B64ENC ]] && [[ $(b64_roundtrip "$v") == "$v" ]]; then
    ok "base64 round-trips through the system codec"
else
    fail "base64 did not round-trip (got '$(b64_roundtrip "$v")' for '$v')"
fi
if (( $+commands[openssl] )); then
    out=$(genpass-base64 60)
    v=$(value "$out")
    if [[ ${#v} -eq 80 && $v == [A-Za-z0-9+/]## ]]; then
        ok "60 bytes print as 80 characters on one line, never wrapped"
    else
        fail "60 bytes printed as '${v}' (${#v} chars)"
    fi
    if [[ $(openssl rand -base64 60 | wc -l) -gt 1 ]]; then
        ok "reference: 'openssl rand -base64 60' wraps at 64 columns, which genpass avoids"
    else
        ok "reference: this openssl did not wrap 60 bytes"
    fi
else
    echo "  [SKIP] openssl is not installed: no unwrapped-output comparison"
fi

echo "-- base64url"
v=$(value "$(genpass-base64url 32)")
if [[ ${#v} -eq 43 && $v != *= ]]; then
    ok "32 bytes give 43 unpadded base64url characters"
else
    fail "32 bytes gave ${#v} characters ('$v')"
fi
if [[ $v == [A-Za-z0-9_-]## ]]; then
    ok "base64url uses only A-Za-z0-9-_"
else
    fail "base64url used characters outside A-Za-z0-9-_: $v"
fi
v=$(value "$(genpass-base64url 4)")
if [[ ${#v} -eq 6 ]]; then
    ok "4 bytes give 6 unpadded base64url characters"
else
    fail "4 bytes gave ${#v} characters ('$v')"
fi
# -- url-safe -> standard -> decode -> encode -> back to url-safe
v=$(value "$(genpass-base64url 24)")
std=${v//-/+}
std=${std//_/\/}
if [[ -n $B64ENC ]]; then
    round=$(b64_roundtrip "$std")
    url=${round//+/-}
    url=${url//\//_}
    url=${url%%=##}
    if [[ $url == "$v" ]]; then
        ok "base64url round-trips through the standard codec"
    else
        fail "base64url did not round-trip ('$url' vs '$v')"
    fi
else
    echo "  [SKIP] no base64 codec: base64url round-trip not checked"
fi

echo "-- padding across every remainder"
bad=''
for n in {1..12}; do
    v=$(value "$(genpass-base64 $n)")
    if (( $#B64ENC )); then
        decoded=$(print -rn -- "$v" | "${B64DEC[@]}" 2>/dev/null | wc -c)
    else
        decoded=$n
    fi
    (( ${#v} == (n / 3) * 4 + (n % 3 ? 4 : 0) && decoded == n )) || bad+=" $n"
done
if [[ -z $bad ]]; then
    ok "1-12 bytes encode and decode back to the same byte count"
else
    fail "wrong length or decoded size for byte counts:$bad"
fi

echo "-- validation"
typeset -a bad
for bad in 'genpass-hex 0' 'genpass-hex 5001' 'genpass-hex abc' 'genpass-hex 32 0' \
           'genpass-hex 32 1001' 'genpass-base64 0' 'genpass-base64url 5001' \
           'genpass base64 nope' 'genpass base64url 8 1001'; do
    : > "$ERR"
    eval "$bad" >/dev/null 2>"$ERR"
    rc=$?
    if [[ $rc -ne 0 && -s "$ERR" ]]; then
        ok "'$bad' fails with a message on stderr"
    else
        fail "'$bad' exited $rc with $( [[ -s "$ERR" ]] && echo a message || echo no message )"
    fi
done
: > "$ERR"
genpass bogus >/dev/null 2>"$ERR"
if [[ $? -ne 0 ]] && grep -F -q "unknown type: bogus" "$ERR"; then
    ok "genpass rejects an unknown type"
else
    fail "genpass accepted an unknown type"
fi
: > "$ERR"
value "$(genpass-hex 24 2)" >/dev/null 2>"$ERR"
if [[ ! -s "$ERR" ]]; then
    ok "a valid encoding writes nothing to stderr"
else
    fail "a valid encoding wrote to stderr: $(<"$ERR")"
fi

echo "-- help and dispatch"
for help_cmd in 'genpass-hex --help' 'genpass-base64 -h' 'genpass-base64url --help'; do
    out=$(eval "$help_cmd" 2>&1)
    if [[ $? -eq 0 && $out == *"Usage: "* ]]; then
        ok "'$help_cmd' prints usage"
    else
        fail "'$help_cmd' did not print usage"
    fi
done
out=$(genpass-hex --help)
if [[ $out == *"openssl rand -hex"* ]]; then
    ok "genpass-hex help names the command it matches"
else
    fail "genpass-hex help does not mention 'openssl rand -hex'"
fi
out=$(genpass-base64url --help)
if [[ $out == *RFC*4648* ]]; then
    ok "genpass-base64url help cites RFC 4648"
else
    fail "genpass-base64url help does not cite RFC 4648"
fi
v=$(value "$(genpass hex 12)")
if [[ ${#v} -eq 24 && $v == [0-9a-f]## ]]; then
    ok "'genpass hex 12' dispatches to genpass-hex"
else
    fail "'genpass hex 12' returned '$v'"
fi
out=( ${(f)"$(genpass base64url 8 2)"} )
if [[ ${#out} -eq 2 ]]; then
    ok "'genpass base64url 8 2' emits two values"
else
    fail "'genpass base64url 8 2' emitted ${#out} values"
fi
out=$(genpass 2>/dev/null)
if [[ $out == *hex* && $out == *base64* && $out == *base64url* ]]; then
    ok "the untyped summary includes the encoding types"
else
    fail "the untyped summary omits an encoding type"
fi
if [[ $out == *"openssl rand"* ]]; then
    fail "the untyped summary leaked a help string into a row"
else
    ok "the untyped summary prints values, not help text"
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
(( FAIL == 0 )) || exit 1
