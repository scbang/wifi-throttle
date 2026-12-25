#!/bin/zsh
set -euo pipefail

support='/Library/Application Support/@APP_NAME@'
rules_file="$support/rules.pf"
applied_file="$support/applied"
anchor='com.apple/@SLUG@'
down_pipe=59712
up_pipe=59713
runtime='/private/var/run/@SLUG@'
token_file="$runtime/pf-token"
active_file="$runtime/active"
failure_file="$runtime/last-failure"
last_pipe_config_file="$runtime/last-pipe-config"
rates_file="$runtime/rates"

# launchd reports every job exit to the background-item database, and an open
# Login Items settings pane can leak launchd ports on those reports until macOS
# panics. Stay resident instead of being relaunched on a timer.
if [[ "${1:-}" == --loop ]]; then
    zmodload zsh/stat zsh/zselect
    state="$support/user-state/state"
    while true; do
        seen=()
        zstat -A seen +inode "$state" 2>/dev/null || true
        "$0" || true
        for half_second in {1..10}; do
            zselect -t 50 || true
            current=()
            zstat -A current +inode "$state" 2>/dev/null || true
            [[ "${current[*]}" == "${seen[*]}" ]] || break
        done
    done
fi

mkdir -p "$runtime"
chmod 700 "$runtime"

configure_pipes() {
    /usr/sbin/dnctl pipe "$down_pipe" config bw "${down_rate}Kbit/s" || return 1
    /usr/sbin/dnctl pipe "$up_pipe" config bw "${up_rate}Kbit/s" || return 1
    print -r -- "$down_rate $up_rate" > "$rates_file"
    print -r -- "$(date +%s)" > "$last_pipe_config_file"
}

delete_owned_pipe() {
    local output
    if output=$(/usr/sbin/dnctl pipe delete "$1" 2>&1); then
        return 0
    fi
    # macOS returns EINVAL when the fixed pipe ID is already absent.
    [[ "$output" == *'setsockopt(IP_DUMMYNET_DEL): Invalid argument'* ]]
}

token_present() {
    [[ -s "$token_file" ]] || return 1
    local references token
    token=$(cat "$token_file")
    references=$(/sbin/pfctl -s References 2>/dev/null) || return 2
    print -r -- "$references" | /usr/bin/awk -v expected="$token" '"x" $3 == "x" expected { found=1 } END { exit !found }'
}

parent_present() {
    local rules
    if ! rules=$(/sbin/pfctl -s dummynet 2>&1); then
        print -u2 -- "$rules"
        return 2
    fi
    [[ "$rules" == *'dummynet-anchor "com.apple/*"'* ]]
}

child_present() {
    local rules
    if ! rules=$(/sbin/pfctl -a "$anchor" -s dummynet 2>&1); then
        print -u2 -- "$rules"
        return 1
    fi
    [[ "$rules" == *"dummynet in"*"on @INTERFACE@ all pipe $down_pipe"* &&
       "$rules" == *"dummynet out"*"on @INTERFACE@ all pipe $up_pipe"* ]]
}

ensure_parent() {
    reloaded=false
    local parent_status
    if parent_present; then
        parent_status=0
    else
        parent_status=$?
    fi
    if (( parent_status == 2 )); then
        return 1
    fi
    if (( parent_status == 1 )); then
        /sbin/pfctl -f /etc/pf.conf || return 1
        parent_present || { print -u2 'PF dummynet anchor still missing after reload'; return 1; }
        reloaded=true
        logger -t @SLUG@ 'reloaded macOS PF base rules to restore dummynet anchor'
    fi
}

clear_own_limit() {
    print -r -- off > "$applied_file"
    # A live dummynet rule with a missing pipe drops packets. Remove rules first.
    if ! /sbin/pfctl -a "$anchor" -F dummynet >/dev/null 2>&1; then
        logger -t @SLUG@ 'anchor cleanup failed; preserving pipes'
        return 1
    fi
    local failed=0
    for pipe in "$down_pipe" "$up_pipe"; do
        delete_owned_pipe "$pipe" || failed=1
    done
    if [[ -s "$token_file" ]]; then
        if token_present; then
            if /sbin/pfctl -X "$(cat "$token_file")" >/dev/null 2>&1; then
                rm -f "$token_file"
            else
                failed=1
            fi
        else
            token_status=$?
            if (( token_status == 1 )); then
                rm -f "$token_file"
            else
                failed=1
            fi
        fi
    fi
    if (( failed )); then
        logger -t @SLUG@ 'cleanup incomplete; retry on next tick'
        return 1
    fi
    rm -f "$active_file"
    rm -f "$last_pipe_config_file" "$rates_file"
}

fail_activation() {
    print -r -- "$(date +%s)" > "$failure_file"
    clear_own_limit || true
    exit 1
}

desired=$("$support/read-state.py" 2>/dev/null) || desired=off
if [[ "$desired" =~ '^on ([0-9]+) ([0-9]+)$' ]]; then
    down_rate=${match[1]}
    up_rate=${match[2]}
else
    desired=off
fi

if [[ "$desired" == off ]]; then
    if [[ -f "$active_file" || -f "$token_file" ]]; then
        clear_own_limit
        logger -t @SLUG@ 'disabled'
    else
        print -r -- off > "$applied_file"
    fi
    exit 0
fi

now=$(date +%s)
if [[ -f "$failure_file" ]]; then
    last_failure=$(cat "$failure_file")
    if (( now - last_failure < 60 )); then
        print -r -- off > "$applied_file"
        exit 0
    fi
fi

token_valid=false
if token_present; then
    token_valid=true
fi
if [[ ! -f "$active_file" || "$token_valid" == false ]]; then
    if [[ -f "$active_file" || -f "$token_file" ]]; then
        clear_own_limit || exit 1
    fi
    print -r -- off > "$applied_file"
    touch "$active_file"
    configure_pipes || fail_activation
    ensure_parent || fail_activation
    /sbin/pfctl -a "$anchor" -f "$rules_file" || fail_activation
    if ! output=$(/sbin/pfctl -E 2>&1); then
        print -r -- "$output" >&2
        fail_activation
    fi
    token=$(print -r -- "$output" | sed -n 's/.*Token *: *\([0-9]*\).*/\1/p' | head -n 1)
    if [[ -z "$token" ]]; then
        print -r -- "$output" >&2
        fail_activation
    fi
    print -r -- "$token" > "$token_file"
    logger -t @SLUG@ "enabled $down_rate/$up_rate Kbit/s on @INTERFACE@"
else
    needs_load=false
    last_pipe_config=0
    [[ -f "$last_pipe_config_file" ]] && last_pipe_config=$(cat "$last_pipe_config_file")
    current_rates=''
    [[ -f "$rates_file" ]] && current_rates=$(cat "$rates_file")
    if [[ "$current_rates" != "$down_rate $up_rate" ]] || (( now - last_pipe_config >= 10 )); then
        configure_pipes || fail_activation
    fi
    ensure_parent || fail_activation
    if [[ "$reloaded" == true ]] || ! child_present; then
        needs_load=true
    fi
    if [[ "$needs_load" == true ]]; then
        # Configure both IDs before restoring rules that send packets to them.
        configure_pipes || fail_activation
        /sbin/pfctl -a "$anchor" -f "$rules_file" || fail_activation
    fi
fi

if ! parent_present || ! child_present || ! token_present; then
    fail_activation
fi
rm -f "$failure_file"
print -r -- "on $down_rate $up_rate" > "$applied_file"
