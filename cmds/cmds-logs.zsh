# --
# log commands
#
# Example help: help_template[test]='Generate phpinfo() file'
#
# --
_debug " -- Loading ${(%):-%N}"

# What help file is this?
help_files[logs]="Commands for dealing with logs."

# - Init help array
typeset -gA help_logs

_debug " -- Loading ${(%):-%N}"

# -- maldet-log
help_logs[maldet-log]='Print out maldet scans from log file in a single line.'
maldet-scans () {
    if [[ -f /usr/local/maldetect/logs/event_log ]]; then
        MALDET_LOG_FILE="/usr/local/maldetect/logs/event_log"
        grep 'scan completed on' ${MALDET_LOG_FILE}
    else
        _error "Couldn't access maldet file at ${MALDET_LOG_FILE}" 0
        return 1
    fi    
}

# ==================================================
# -- oc-logs - find OpenChamber (or OpenCode) logs and show or follow them
# ==================================================
help_logs[oc-logs]='Find and show or follow OpenChamber logs (last 100 lines by default)'
function oc-logs () {
    local -a opts_help opts_follow opts_lines opts_port opts_verbose
    local usage='usage: oc-logs [-h|--help] [-f|--follow] [-n|--lines N] [-p|--port PORT] [-v|--verbose] [openchamber|opencode]'
    zparseopts -D -E -- h=opts_help -help=opts_help \
        f=opts_follow -follow=opts_follow \
        n:=opts_lines -lines:=opts_lines \
        p:=opts_port -port:=opts_port \
        v=opts_verbose -verbose=opts_verbose || {
        print -u2 -r -- "$usage"
        return 1
    }
    if (( ${#opts_help} )); then
        print -r -- "$usage"
        return 0
    fi

    local target="${1:-openchamber}"
    local kind lines=100 port='' follow=0 verbose=0
    case "$target" in
        openchamber|ch) kind='openchamber' ;;
        opencode|oc) kind='opencode' ;;
        *) print -u2 -r -- "$usage"; return 1 ;;
    esac
    if (( ${#opts_lines} )); then
        lines="${opts_lines[-1]}"
        if [[ "$lines" != <-> || "$lines" -le 0 ]]; then
            print -u2 -r -- "oc-logs: --lines needs a positive integer"
            print -u2 -r -- "$usage"
            return 1
        fi
    fi
    if (( ${#opts_port} )); then
        port="${opts_port[-1]}"
        if [[ "$kind" != 'openchamber' || "$port" != <-> ]]; then
            print -u2 -r -- "oc-logs: --port needs a numeric port and applies to openchamber only"
            print -u2 -r -- "$usage"
            return 1
        fi
    fi
    (( ${#opts_follow} )) && follow=1
    (( ${#opts_verbose} )) && verbose=1

    local -a dirs=() seen=() probe=() matches=() tail_args=( -n "$lines" ) jargs=() dargs=()
    local -a homes=( /home/*(/) )
    [[ -n "${OCLOGS_HOMES:-}" ]] && homes=( ${(s/:/)OCLOGS_HOMES} )
    local d h f='' container='' scope='' found_unit=0
    if [[ "$kind" == 'openchamber' ]]; then
        dirs=(
            "${OCLOGS_DIR:-}"
            "${OPENCHAMBER_LOG_DIR:-}"
            "${XDG_CONFIG_HOME:-$HOME/.config}/openchamber/logs"
            "$HOME/.config/openchamber/logs"
            "${XDG_DATA_HOME:-$HOME/.local/share}/openchamber/logs"
            "$HOME/.local/share/openchamber/logs"
            "${XDG_STATE_HOME:-$HOME/.local/state}/openchamber/logs"
            "$HOME/.local/state/openchamber/logs"
            '/var/log/openchamber'
        )
        for h in "${homes[@]}"; do
            dirs+=("$h/.config/openchamber/logs" "$h/.local/share/openchamber/logs")
        done
    else
        dirs=(
            "${OCLOGS_DIR:-}"
            "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/log"
            "$HOME/.local/share/opencode/log"
            "${XDG_STATE_HOME:-$HOME/.local/state}/opencode/log"
            "$HOME/.local/state/opencode"
            "$HOME/.opencode/log"
            '/var/log/opencode'
            '/root/.local/share/opencode/log'
        )
        if (( $+commands[opencode] )); then
            d=$(opencode debug paths 2>/dev/null | awk '/^log[[:space:]]/ {print $NF; exit}')
            [[ -n "$d" ]] && dirs=("$d" "${dirs[@]}")
        fi
        for h in "${homes[@]}"; do
            dirs+=("$h/.local/share/opencode/log")
        done
    fi

    for d in "${dirs[@]}"; do
        [[ -n "$d" && -d "$d" ]] || continue
        (( ${seen[(Ie)$d]} )) && continue
        seen+=("$d")
        probe+=("$d")
    done
    for d in "${probe[@]}"; do
        (( verbose )) && _debug "oc-logs: probing $d"
        if [[ -n "$port" ]]; then
            matches=( "$d"/openchamber-"$port".log(.Nom[1]) )
        else
            matches=( "$d"/*.log(.Nom[1]) )
        fi
        if (( ${#matches} )); then
            f="${matches[1]}"
            break
        fi
    done

    if [[ -n "$f" ]]; then
        (( follow )) && tail_args+=( -F )
        print -r -- "==> $f"
        if [[ -r "$f" ]]; then
            tail "${tail_args[@]}" -- "$f"
            return $?
        fi
        if (( $+commands[sudo] )) && sudo -n tail "${tail_args[@]}" -- "$f"; then
            return 0
        fi
        print -u2 -r -- "oc-logs: cannot read $f; fix its permissions or use sudo -n"
        return 1
    fi
    if [[ -n "$port" ]]; then
        print -u2 -r -- "oc-logs: no openchamber-$port.log found. Searched:"
        for d in "${probe[@]}"; do print -u2 -r -- "  $d"; done
        return 1
    fi

    if (( $+commands[systemctl] )); then
        if [[ -n "$(systemctl --user list-unit-files openchamber.service 2>/dev/null | grep openchamber.service)" ]]; then
            scope='--user'
            found_unit=1
        elif [[ -n "$(systemctl list-unit-files openchamber.service 2>/dev/null | grep openchamber.service)" ]]; then
            scope=''
            found_unit=1
        fi
    fi
    if (( found_unit )); then
        jargs=( -u openchamber -n "$lines" )
        (( follow )) && jargs+=( -f )
        if [[ -n "$scope" ]]; then
            jargs=( --user "${jargs[@]}" )
            print -r -- '==> journalctl --user -u openchamber'
            journalctl "${jargs[@]}" && return 0
        else
            print -r -- '==> journalctl -u openchamber'
            { journalctl "${jargs[@]}" 2>/dev/null && return 0; } || true
            if (( $+commands[sudo] )) && sudo -n journalctl "${jargs[@]}"; then
                return 0
            fi
            print -u2 -r -- 'oc-logs: cannot read the openchamber journal; use sudo -n'
            return 1
        fi
    fi

    if (( $+commands[docker] )); then
        container=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -m1 openchamber)
        if [[ -n "$container" ]]; then
            dargs=( logs -n "$lines" )
            (( follow )) && dargs+=( -f )
            print -r -- "==> docker logs $container"
            docker "${dargs[@]}" "$container" && return 0
        fi
    fi
    if (( follow )) && (( $+commands[openchamber] )); then
        print -r -- '==> openchamber logs'
        openchamber logs && return 0
    fi

    print -u2 -r -- "oc-logs: no $kind logs found. Searched:"
    for d in "${dirs[@]}"; do
        [[ -n "$d" ]] && print -u2 -r -- "  $d"
    done
    print -u2 -r -- "Try: sudo find / -path '*$kind*' -name '*.log' -mmin -60 2>/dev/null"
    return 1
}