#!/usr/bin/env bash
set -euo pipefail

CMD="${1:-status}"
OMARCHY_DIR="${HOME}/.local/share/omarchy"
BIN_DIR="${HOME}/.local/bin"
STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/quickshell"
FLAG_FILE="${STATE_DIR}/omarchy-active"

find_pids() {
    ps -eo pid=,args= | awk -v bin="${BIN_DIR}/omarchy-launch-shell" -v sh="${OMARCHY_DIR}/shell" '
        ($0 ~ bin || ($0 ~ /quickshell/ && $0 ~ sh)) && $0 !~ /awk|omarchy_ctl\.sh/ { print $1 }
    '
}

case "$CMD" in
    start)
        mkdir -p "${STATE_DIR}" "${HOME}/.config/omarchy/themes"
        printf '1\n' > "${FLAG_FILE}"
        export OMARCHY_PATH="${OMARCHY_DIR}"
        export PATH="${BIN_DIR}:${PATH}"
        systemctl --user set-environment OMARCHY_PATH="${OMARCHY_DIR}" 2>/dev/null || true
        if [[ -z "$(find_pids)" ]]; then
            setsid -f "${BIN_DIR}/omarchy-launch-shell" </dev/null >/dev/null 2>&1
        fi
        ;;
    stop)
        rm -f "${FLAG_FILE}"
        pids="$(find_pids || true)"
        if [[ -n "$pids" ]]; then
            kill -TERM $pids 2>/dev/null || true
            sleep 0.2
            rem="$(find_pids || true)"
            if [[ -n "$rem" ]]; then
                kill -KILL $rem 2>/dev/null || true
            fi
        fi
        ;;
    status)
        if [[ -n "$(find_pids)" ]]; then
            echo '{"running":true}'
        else
            echo '{"running":false}'
        fi
        ;;
    *)
        echo "usage: $0 {start|stop|status}" >&2
        exit 2
        ;;
esac
