#!/usr/bin/env bash
# weechat-relay — enable / inspect / disable the WeeChat relay on a running instance
#
# Development: attach a client to the already-running TUI.
# General use: the same relay config is what weechat-headless serves (see README).
#
# Listeners are ipv4.weechat / ipv4.api. A plain "weechat"/"api" name with
# bind_address=127.0.0.1 and relay.network.ipv6=on (the default) creates the
# port option but never binds — WeeChat then reports "already exists" / "port
# is already used" on the next add.
#
# Usage:
#   weechat-relay enable              bind 127.0.0.1, set password, add ports
#   weechat-relay enable --reset-password
#   weechat-relay status
#   weechat-relay password            print the secured relay password
#   weechat-relay disable             remove the weechat + api listeners
#
# Environment (optional):
#   WEECHAT_RELAY_PORT       weechat protocol (default 9000)
#   WEECHAT_RELAY_API_PORT   api protocol     (default 9001)
#   WEECHAT_RELAY_BIND       bind address     (default 127.0.0.1)
#
# Requires: weechat-cmd (debug socket). Never uses the FIFO.
# The debug socket reads one line per connection — keep !py requests on one line.

set -euo pipefail

BIND="${WEECHAT_RELAY_BIND:-127.0.0.1}"
WEECHAT_PORT="${WEECHAT_RELAY_PORT:-9000}"
API_PORT="${WEECHAT_RELAY_API_PORT:-9001}"
WEECHAT_NAME="ipv4.weechat"
API_NAME="ipv4.api"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if command -v weechat-cmd >/dev/null 2>&1; then
    WCMD=(weechat-cmd)
elif [[ -x "$SCRIPT_DIR/weechat-cmd.sh" ]]; then
    WCMD=("$SCRIPT_DIR/weechat-cmd.sh")
else
    echo "error: weechat-cmd not found" >&2
    exit 1
fi

wcmd() {
    "${WCMD[@]}" "$@"
}

usage() {
    sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
}

need_running() {
    if ! wcmd '${info:version}' >/dev/null 2>&1; then
        echo "error: WeeChat debug socket not reachable (is WeeChat running?)" >&2
        echo "  For a daemon, start: systemctl --user start weechat-headless.service" >&2
        exit 1
    fi
}

has_sec_password() {
    [[ "$(wcmd '${if:${sec.data.relay_password}?yes:no}')" == "yes" ]]
}

generate_password() {
    python3 -c 'import secrets; print(secrets.token_urlsafe(24))'
}

# One "name port" line per configured listener. Debug socket is one line.
relay_lines() {
    wcmd '!py import weechat as w; h=w.infolist_get("option","","relay.port.*"); r=[]; exec("while h and w.infolist_next(h):\n r.append(w.infolist_string(h,\"full_name\")[11:]+\" \"+w.infolist_string(h,\"value\"))"); h and w.infolist_free(h); print("\n".join(r))'
}

has_relay() {
    local name="$1"
    grep -qE "^${name} " <<<"$(relay_lines)"
}

ensure_relay() {
    local name="$1" port="$2"
    if has_relay "$name"; then
        echo "=> ${name} already configured on ${BIND}:${port}"
        return 0
    fi
    wcmd "/relay add ${name} ${port}"
    echo "=> added ${name} on ${BIND}:${port}"
}

cmd_status() {
    need_running
    local bind pass_set version
    version="$(wcmd '${info:version}')"
    bind="$(wcmd '${relay.network.bind_address}')"
    if [[ -z "$bind" ]]; then
        bind="(all interfaces — unsafe once a TCP port is added)"
    fi
    if has_sec_password; then
        pass_set="yes (sec.data.relay_password)"
    else
        pass_set="no"
    fi

    echo "WeeChat:    $version"
    echo "Bind:       $bind"
    echo "Password:   $pass_set"
    echo "Listeners:"
    local lines
    lines="$(relay_lines)"
    if [[ -z "${lines//$'\n'/}" ]]; then
        echo "  (none)"
    else
        while IFS= read -r line; do
            [[ -n "$line" ]] && echo "  $line"
        done <<< "$lines"
    fi
    echo
    echo "Clients:"
    echo "  weechat protocol  ws://127.0.0.1:${WEECHAT_PORT}     (Glowing Bear, weechat-android)"
    echo "  api protocol      http://127.0.0.1:${API_PORT}      (WeeChat /remote, REST)"
}

cmd_password() {
    need_running
    if ! has_sec_password; then
        echo "error: no relay password set (run: weechat-relay enable)" >&2
        exit 1
    fi
    wcmd '${sec.data.relay_password}'
}

cmd_enable() {
    need_running
    local reset=0
    if [[ "${1:-}" == "--reset-password" ]]; then
        reset=1
    elif [[ -n "${1:-}" ]]; then
        echo "error: unknown argument: $1" >&2
        usage >&2
        exit 1
    fi

    local password=""
    if (( reset )) || ! has_sec_password; then
        password="$(generate_password)"
        wcmd "/secure set relay_password ${password}"
        echo "=> stored new password in /secure relay_password"
    else
        echo "=> keeping existing /secure relay_password (use --reset-password to rotate)"
    fi

    wcmd "/set relay.network.bind_address ${BIND}"
    wcmd '/set relay.network.password ${sec.data.relay_password}'

    # Drop the dual-stack names if they were added earlier — they occupy the
    # port numbers without binding when ipv6 is on and bind is 127.0.0.1.
    if has_relay weechat; then
        wcmd "/relay del weechat"
        echo "=> removed non-listening weechat (use ${WEECHAT_NAME} instead)"
    fi
    if has_relay api; then
        wcmd "/relay del api"
        echo "=> removed non-listening api (use ${API_NAME} instead)"
    fi

    ensure_relay "$WEECHAT_NAME" "$WEECHAT_PORT"
    ensure_relay "$API_NAME" "$API_PORT"

    wcmd "/save relay"
    wcmd "/save sec"

    echo
    if [[ -n "$password" ]]; then
        echo "Relay password (save this; also: weechat-relay password):"
        echo "  $password"
        echo
    fi
    echo "Attach a WeeChat client (temp home, does not touch this config):"
    echo "  weechat -t"
    echo "  /remote add local http://127.0.0.1:${API_PORT} -password=\$(weechat-relay password)"
    echo "  /remote connect local"
    echo
    cmd_status
}

cmd_disable() {
    need_running
    local removed=0 name
    for name in "$WEECHAT_NAME" "$API_NAME" weechat api unix.weechat unix.api; do
        if has_relay "$name"; then
            wcmd "/relay del ${name}"
            echo "=> removed ${name}"
            removed=1
        fi
    done
    if (( removed == 0 )); then
        echo "=> no listeners to remove"
    fi
    wcmd "/save relay"
    cmd_status
}

case "${1:-}" in
    enable)   shift; cmd_enable "${1:-}" ;;
    status)   cmd_status ;;
    password) cmd_password ;;
    disable)  cmd_disable ;;
    -h|--help|help|"") usage ;;
    *)
        echo "error: unknown command: $1" >&2
        usage >&2
        exit 1
        ;;
esac
