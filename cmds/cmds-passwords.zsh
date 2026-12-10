# ==================================================
# -- password generation commands
# ==================================================
_debug " -- Loading ${(%):-%N}"
help_files[passwords]='Password generation commands'
typeset -gA help_passwords

zmodload zsh/system zsh/mathfunc 2>/dev/null

# ==============================================
# -- _genpass_error - print error to stderr (works standalone)
# ==============================================
function _genpass_error () {
    if (( $+functions[_error] )); then
        _error "$@"
    else
        print -ru2 -- "$@"
    fi
}

# ==============================================
# -- _genpass_rand - set REPLY to a uniform random integer in [1, max]
# ==============================================
function _genpass_rand () {
    local max=$1 c
    while true; do
        sysread -s1 c < /dev/urandom || return 1
        # Avoid bias towards smaller numbers (rejection sampling)
        (( #c < 256 / max * max )) && break
    done
    typeset -g REPLY=$(( #c % max + 1 ))
}

# ==============================================
# -- _genpass_entropy - print entropy in bits for a charset size and length
# ==============================================
function _genpass_entropy () {
    local charset_size=$1 length=$2
    local -F 1 bits
    bits=$(( length * log(charset_size) / log(2) ))
    if (( bits == int(bits) )); then
        print -rn -- "(${bits%.*} bits)"
    else
        print -rn -- "(${bits} bits)"
    fi
}

# ==============================================
# -- _genpass_bits - print "(N bits)" for an exact random-bit count
# -- Used by the encodings, where the output length overstates the entropy
# -- because of padding and encoding overhead.
# ==============================================
function _genpass_bits () {
    print -rn -- "($1 bits)"
}

# ==============================================
# -- _genpass_rand_byte - set REPLY to a uniform random byte in [0, 255]
# -- A NUL byte is a valid value here: $#c reads the code, not the character.
# ==============================================
function _genpass_rand_byte () {
    local c
    sysread -s1 c < /dev/urandom || return 1
    typeset -g REPLY=$(( #c ))
}

# ==============================================
# -- _genpass_bytes_check
# -- validate a random-byte count: 1-5000 keeps 10000 hex chars as the ceiling
# ==============================================
function _genpass_bytes_check () {
    local cmd=$1 bytes=$2 count=$3
    if [[ $bytes != <1-5000> ]]; then
        _genpass_error "$cmd: invalid bytes: $bytes (must be 1-5000)"
        return 1
    fi
    if [[ $count != <1-1000> ]]; then
        _genpass_error "$cmd: invalid count: $count (must be 1-1000)"
        return 1
    fi
}

# ==================================================
# -- genpass-alnum - generate alphanumeric password (no special chars)
# ==================================================
help_passwords[genpass-alnum]='Generate alphanumeric password (no special chars)'
function genpass-alnum () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-alnum [length] [count]"
        return 0
    fi

    local length=${1:-32} count=${2:-1}
    if [[ $length != <1-10000> ]]; then
        _genpass_error "genpass-alnum: invalid length: $length (must be 1-10000)"
        return 1
    fi
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-alnum: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local -r chars='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
    local REPLY i j pwd
    for (( i = 0; i < count; i++ )); do
        pwd=''
        for (( j = 0; j < length; j++ )); do
            _genpass_rand $#chars || return 1
            pwd+=$chars[REPLY]
        done
        print -r -- "$pwd $(_genpass_entropy $#chars $length)"
    done
}

# ==================================================
# -- genpass-alnumnix - generate alphanumeric + shell-safe special chars
# ==================================================
help_passwords[genpass-alnumnix]='Generate alphanumeric + shell-safe special chars (safe unquoted)'
function genpass-alnumnix () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-alnumnix [length] [count]"
        echo ""
        echo "Alphanumeric plus special chars that are inert to POSIX shells even when"
        echo "unquoted and without history expansion. Special chars used:"
        echo "    % + , - . / : @ _"
        echo "Excludes quotes, backslash, backtick, dollar, bang, hash, tilde, equals,"
        echo "semicolon, ampersand, pipe, redirection, brackets, braces, parentheses,"
        echo "glob and space."
        return 0
    fi

    local length=${1:-32} count=${2:-1}
    if [[ $length != <1-10000> ]]; then
        _genpass_error "genpass-alnumnix: invalid length: $length (must be 1-10000)"
        return 1
    fi
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-alnumnix: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local -r chars='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789%+,-./:@_'
    local REPLY i j pwd
    for (( i = 0; i < count; i++ )); do
        pwd=''
        for (( j = 0; j < length; j++ )); do
            _genpass_rand $#chars || return 1
            pwd+=$chars[REPLY]
        done
        print -r -- "$pwd $(_genpass_entropy $#chars $length)"
    done
}

# ==================================================
# -- genpass-special - generate password with special chars (printable ASCII)
# ==================================================
help_passwords[genpass-special]='Generate password with special chars (printable ASCII)'
function genpass-special () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-special [length] [count]"
        return 0
    fi

    local length=${1:-32} count=${2:-1}
    if [[ $length != <1-10000> ]]; then
        _genpass_error "genpass-special: invalid length: $length (must be 1-10000)"
        return 1
    fi
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-special: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local -r chars=$'!\"#$%&\'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~'
    local REPLY i j pwd
    for (( i = 0; i < count; i++ )); do
        pwd=''
        for (( j = 0; j < length; j++ )); do
            _genpass_rand $#chars || return 1
            pwd+=$chars[REPLY]
        done
        print -r -- "$pwd $(_genpass_entropy $#chars $length)"
    done
}

# ==============================================
# -- _genpass_b64_encode - print base64 of N random bytes
# -- $1 bytes, $2 alphabet (64 chars), $3 padding (1 appends '=', 0 omits it)
# ==============================================
function _genpass_b64_encode () {
    local -i remaining=$1 pad=$3 b1 b2 b3 c1 c2 c3 c4
    local alphabet=$2 out=''
    local REPLY

    while (( remaining >= 3 )); do
        _genpass_rand_byte || return 1; b1=$REPLY
        _genpass_rand_byte || return 1; b2=$REPLY
        _genpass_rand_byte || return 1; b3=$REPLY
        (( c1 = b1 >> 2 ))
        (( c2 = ((b1 & 3) << 4) | (b2 >> 4) ))
        (( c3 = ((b2 & 15) << 2) | (b3 >> 6) ))
        (( c4 = b3 & 63 ))
        out+=${alphabet[c1+1]}${alphabet[c2+1]}${alphabet[c3+1]}${alphabet[c4+1]}
        (( remaining -= 3 ))
    done

    if (( remaining == 1 )); then
        _genpass_rand_byte || return 1; b1=$REPLY
        (( c1 = b1 >> 2 ))
        (( c2 = (b1 & 3) << 4 ))
        out+=${alphabet[c1+1]}${alphabet[c2+1]}
        (( pad )) && out+='=='
    elif (( remaining == 2 )); then
        _genpass_rand_byte || return 1; b1=$REPLY
        _genpass_rand_byte || return 1; b2=$REPLY
        (( c1 = b1 >> 2 ))
        (( c2 = ((b1 & 3) << 4) | (b2 >> 4) ))
        (( c3 = (b2 & 15) << 2 ))
        out+=${alphabet[c1+1]}${alphabet[c2+1]}${alphabet[c3+1]}
        (( pad )) && out+='='
    fi

    print -r -- "$out"
}

# ==================================================
# -- genpass-hex - random bytes as lowercase hex (openssl rand -hex)
# ==================================================
help_passwords[genpass-hex]='Generate random bytes as hex (openssl rand -hex N)'
function genpass-hex () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-hex [bytes] [count]"
        echo ""
        echo "Prints two lowercase hex characters per random byte, the same output"
        echo "'openssl rand -hex N' gives. Default is 32 bytes (64 chars, 256 bits)."
        return 0
    fi

    local bytes=${1:-32} count=${2:-1}
    _genpass_bytes_check genpass-hex $bytes $count || return 1

    local REPLY i j pwd hexpart
    for (( i = 0; i < count; i++ )); do
        pwd=''
        for (( j = 0; j < bytes; j++ )); do
            _genpass_rand_byte || return 1
            printf -v hexpart '%02x' $REPLY
            pwd+=$hexpart
        done
        print -r -- "$pwd $(_genpass_bits $(( bytes * 8 )))"
    done
}

# ==================================================
# -- genpass-base64 - random bytes as standard base64 (openssl rand -base64)
# ==================================================
help_passwords[genpass-base64]='Generate random bytes as base64 (openssl rand -base64 N)'
function genpass-base64 () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-base64 [bytes] [count]"
        echo ""
        echo "Prints standard base64 (letters, digits, '+' and '/') with '=' padding:"
        echo "the same characters 'openssl rand -base64 N' prints, but never wrapped,"
        echo "so it stays on one line past 48 bytes where openssl inserts a newline"
        echo "every 64 columns. Default is 32 bytes (44 chars, 256 bits)."
        echo ""
        echo "This is the form a Basic auth header carries: generate a password with"
        echo "another type, then base64 the pair:"
        echo "    printf '%s' \"user:pass\" | base64"
        echo "For URLs, filenames and JWT secrets use genpass-base64url instead."
        return 0
    fi

    local bytes=${1:-32} count=${2:-1}
    _genpass_bytes_check genpass-base64 $bytes $count || return 1

    local -r alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
    local -i i
    local out
    for (( i = 0; i < count; i++ )); do
        out=$(_genpass_b64_encode $bytes $alphabet 1) || return 1
        print -r -- "$out $(_genpass_bits $(( bytes * 8 )))"
    done
}

# ==================================================
# -- genpass-base64url - random bytes as URL-safe base64, unpadded (RFC 4648 5)
# ==================================================
help_passwords[genpass-base64url]='Generate random bytes as URL-safe base64, unpadded (RFC 4648)'
function genpass-base64url () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-base64url [bytes] [count]"
        echo ""
        echo "Prints base64url from RFC 4648 section 5: 'A-Za-z0-9-_' with no '='"
        echo "padding, so it is safe in URLs, filenames, cookies and JWT secrets."
        echo "Default is 32 bytes (43 chars, 256 bits)."
        return 0
    fi

    local bytes=${1:-32} count=${2:-1}
    _genpass_bytes_check genpass-base64url $bytes $count || return 1

    local -r alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
    local -i i
    local out
    for (( i = 0; i < count; i++ )); do
        out=$(_genpass_b64_encode $bytes $alphabet 0) || return 1
        print -r -- "$out $(_genpass_bits $(( bytes * 8 )))"
    done
}

# ==================================================
# -- genpass-apple - pronounceable pseudoword passphrase (cvccvc)
# ==================================================
help_passwords[genpass-apple]='Generate pronounceable pseudoword passphrase'
function genpass-apple () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-apple [count]"
        return 0
    fi

    local count=${1:-1}
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-apple: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local -r vowels=aeiouy
    local -r consonants=bcdfghjklmnpqrstvwxz
    local -r digits=0123456789
    local REPLY chars c pwd digit
    local -a words
    local i j k
    for (( i = 0; i < count; i++ )); do
        words=()
        for (( j = 0; j < 6; j++ )); do
            words+=('')
            for (( k = 0; k < 2; k++ )); do
                for chars in $consonants $vowels $consonants; do
                    _genpass_rand $#chars || return 1
                    words[-1]+=$chars[REPLY]
                done
            done
        done
        pwd=${(j:-:)words}
        # Replace either the first or the last character in one of the words with a digit
        _genpass_rand $#digits || return 1
        digit=$digits[REPLY]
        _genpass_rand $((2 * $#words)) || return 1
        pwd[REPLY/2*7+2*(REPLY%2)-1]=$digit
        # Convert one lower-case character to upper case (locale-safe via octal printf)
        while true; do
            _genpass_rand $#pwd || return 1
            [[ $vowels$consonants == *$pwd[REPLY]* ]] && break
        done
        c=$pwd[REPLY]
        printf -v c '%o' $((#c - 32))
        printf "%s\\$c%s" "$pwd[1,REPLY-1]" "$pwd[REPLY+1,-1]"
        print -r -- " $(_genpass_entropy 5760000 6)"
    done
}

# ==================================================
# -- genpass-monkey - unambiguous base32-style password (26 chars)
# ==================================================
help_passwords[genpass-monkey]='Generate unambiguous base32-style password (26 chars)'
function genpass-monkey () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-monkey [count]"
        return 0
    fi

    local count=${1:-1}
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-monkey: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local -r chars=abcdefghjkmnpqrstvwxyz0123456789
    local REPLY i j
    for (( i = 0; i < count; i++ )); do
        for (( j = 0; j < 26; j++ )); do
            _genpass_rand $#chars || return 1
            print -rn -- $chars[REPLY]
        done
        print -r -- " $(_genpass_entropy $#chars 26)"
    done
}

# ==============================================
# -- _genpass_xkcd_pkg_hint
# -- print distro-specific install hint when no system word list is found
# ==============================================
function _genpass_xkcd_pkg_hint () {
    if [[ ! -e /etc/os-release ]]; then
        return 0
    fi
    local distro pkg
    distro=$(source /etc/os-release; print -r -- ${ID:-})
    distro=${distro//\"/}
    case $distro in
        ubuntu|debian|linuxmint|pop|kali|raspbian|elementary) pkg=wamerican ;;
        fedora|rhel|centos|rocky|almalinux|amzn|suse|opensuse*) pkg=words ;;
        arch|manjaro|endeavouros|artix) pkg=words ;;
        *) return 0 ;;
    esac
    if (( $+commands[apt-get] )); then
        print -ru2 -- "Install a word list with: sudo apt install $pkg"
    elif (( $+commands[dnf] )) || (( $+commands[yum] )); then
        print -ru2 -- "Install a word list with: sudo dnf install $pkg"
    elif (( $+commands[zypper] )); then
        print -ru2 -- "Install a word list with: sudo zypper install $pkg"
    elif (( $+commands[pacman] )); then
        print -ru2 -- "Install a word list with: sudo pacman -S $pkg"
    else
        print -ru2 -- "Install the '$pkg' package to provide a system word list"
    fi
}

# ==================================================
# -- genpass-xkcd - word passphrase from /usr/share/dict/words
# ==================================================
help_passwords[genpass-xkcd]='Generate word passphrase (xkcd style)'
function genpass-xkcd () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass-xkcd [count]"
        return 0
    fi

    local count=${1:-1}
    if [[ $count != <1-1000> ]]; then
        _genpass_error "genpass-xkcd: invalid count: $count (must be 1-1000)"
        return 1
    fi

    local dict=${GENPASS_DICT:-/usr/share/dict/words}
    if [[ ! -e $dict ]]; then
        for dict in /usr/share/dict/words /usr/share/dict/american-english /usr/share/dict/linux.words; do
            [[ -e $dict ]] && break
        done
    fi
    if [[ ! -e $dict ]]; then
        _genpass_error "genpass-xkcd: no word list found (tried \$GENPASS_DICT, /usr/share/dict/words, /usr/share/dict/american-english, /usr/share/dict/linux.words)"
        _genpass_xkcd_pkg_hint
        return 1
    fi

    setopt local_options extended_glob
    local -a words
    words=(${(M)${(f)"$(<$dict)"}:#[a-zA-Z](#c1,6)}) || return 1
    if (( $#words < 2 )); then
        _genpass_error "genpass-xkcd: not enough suitable words in $dict"
        return 1
    fi

    # Each word adds log2($#words) bits; need at least 128 bits of security margin
    local -i n=$((ceil(128. / (log($#words) / log(2)))))
    local c rnd i j k
    for (( i = 0; i < count; i++ )); do
        print -rn -- $n
        for (( j = 0; j < n; j++ )); do
            while true; do
                # Generate a random number in [0, 2**31) and avoid bias
                rnd=0
                for (( k = 0; k < 4; k++ )); do
                    sysread -s1 c < /dev/urandom || return 1
                    (( rnd = (~(1 << 23) & rnd) << 8 | #c ))
                done
                (( rnd < 16#7FFFFFFF / $#words * $#words )) && break
            done
            print -rn -- -$words[rnd%$#words+1]
        done
        print -r -- " $(_genpass_entropy $#words $n)"
    done
}

# ==================================================
# -- genpass - generate passwords of multiple types
# ==================================================
help_passwords[genpass]='Generate passwords (alnum|alnumnix|special|hex|base64|base64url|apple|monkey|xkcd); no type generates all'
function genpass () {
    local -a opts_help
    zparseopts -D -E -- h=opts_help -help=opts_help
    if [[ -n $opts_help ]]; then
        echo "Usage: genpass [type] [args...]"
        echo ""
        echo "Types:"
        echo "    alnum [length] [count]    Alphanumeric only (no special chars), default 32 chars"
        echo "    alnumnix [length] [count] Alphanumeric + shell-safe special chars, default 32 chars"
        echo "    special [length] [count]  Printable ASCII incl. special chars, default 32 chars"
        echo "    hex [bytes] [count]       Lowercase hex, as 'openssl rand -hex N', default 32 bytes"
        echo "    base64 [bytes] [count]    Standard base64 with '=' padding, default 32 bytes"
        echo "    base64url [bytes] [count] URL-safe base64, unpadded, default 32 bytes"
        echo "    apple [count]             Pronounceable pseudowords"
        echo "    monkey [count]            Unambiguous base32-style, 26 chars"
        echo "    xkcd [count]              Word passphrase from /usr/share/dict/words"
        echo ""
        echo "The byte types take a random-byte count, not a character count: N bytes"
        echo "give 2N hex chars and about 4N/3 base64 chars."
        echo ""
        echo "With no type, all password types are generated (each labeled)."
        echo "Each password is printed with its entropy in bits."
        return 0
    fi

    if [[ $# -eq 0 ]]; then
        local label line err errf
        local -a labels pws bts errs
        local -i maxlen=0 i
        for label in alnum alnumnix special hex base64 base64url apple monkey xkcd; do
            errf=${TMPDIR:-/tmp}/genpass_err.$$
            line=$(genpass-$label 2>$errf)
            err=$(<$errf)
            rm -f $errf
            if [[ -n $line ]]; then
                labels+=($label)
                pws+=("${line%% \(*}")
                bts+=("(${line##* \(}")
                (( ${#pws[-1]} > maxlen )) && maxlen=${#pws[-1]}
            elif [[ -n $err ]]; then
                errs+=("$label: $err")
            fi
        done
        printf '%-10s %-*s %s\n' "Type" "$maxlen" "Password" "Entropy"
        print -r -- "$(printf '%.0s-' {1..$((maxlen + 23))})"
        for i in {1..${#pws}}; do
            printf '%-10s %-*s %s\n' "$labels[$i]:" "$maxlen" "$pws[$i]" "$bts[$i]"
        done
        if (( $#errs )); then
            print -r -- ""
            for e in $errs; do
                _genpass_error "$e"
            done
        fi
        return 0
    fi

    local type=$1
    shift 2>/dev/null || true
    case $type in
        alnum)     genpass-alnum "$@" ;;
        alnumnix)  genpass-alnumnix "$@" ;;
        special)   genpass-special "$@" ;;
        hex)       genpass-hex "$@" ;;
        base64)    genpass-base64 "$@" ;;
        base64url) genpass-base64url "$@" ;;
        apple)     genpass-apple "$@" ;;
        monkey)    genpass-monkey "$@" ;;
        xkcd)      genpass-xkcd "$@" ;;
        *)
            _genpass_error "genpass: unknown type: $type"
            echo "Usage: genpass <type> [args...] (alnum|alnumnix|special|hex|base64|base64url|apple|monkey|xkcd)"
            return 1
            ;;
    esac
}