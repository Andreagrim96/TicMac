# shellcheck shell=bash
# Helpers shared by TicMac's scripts. Sourced, not executed. Written for macOS's bash 3.2.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC2034 # used by the scripts that source this file
BUILD_DIR="$ROOT/build"

if [[ -t 1 ]]; then
    BOLD=$'\033[1m' YELLOW=$'\033[33m' RED=$'\033[31m' RESET=$'\033[0m'
else
    BOLD="" YELLOW="" RED="" RESET=""
fi

# project_version: the marketing version: $VERSION when set, else the VERSION file (else 1.0.0).
project_version() {
    if [[ -n "${VERSION:-}" ]]; then
        printf '%s\n' "$VERSION"
    elif [[ -f "$ROOT/VERSION" ]]; then
        tr -d '[:space:]' < "$ROOT/VERSION"
    else
        echo 1.0.0
    fi
}

step() { printf '%s==> %s%s\n' "$BOLD" "$*" "$RESET"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '%s!!  %s%s\n' "$YELLOW" "$*" "$RESET" >&2; }
die() {
    printf '%sERRORE: %s%s\n' "$RED" "$*" "$RESET" >&2
    exit 1
}

# run_with_timeout <seconds> <command> [args...]
# Runs the command and stops it if it is still running after <seconds> (macOS has no `timeout`).
# Returns the command's exit status, or 124 when it had to be stopped (as GNU timeout does).
run_with_timeout() {
    local seconds=$1 pid status=0 timed_out=0
    shift
    "$@" &
    pid=$!
    # A background job of a script ignores Ctrl-C, so forward it explicitly.
    trap 'kill "$pid" 2>/dev/null; exit 130' INT TERM
    local deadline=$((SECONDS + seconds))
    # Quiet: bash's own notice when the command is killed by a signal ("Killed: 9") would only
    # repeat what the exit status tells.
    while kill -0 "$pid"; do
        if ((SECONDS >= deadline)); then
            kill "$pid" || true
            timed_out=1
            break
        fi
        sleep 0.2
    done 2>/dev/null
    wait "$pid" 2>/dev/null || status=$?
    trap - INT TERM
    if ((timed_out)); then
        warn "$(basename "$1") non ha finito entro $seconds s: interrotto"
        return 124
    fi
    return "$status"
}

# exit_description <status>: how a command ended, e.g. "codice 1" or "codice 137 (segnale KILL)".
exit_description() {
    local signal
    if (($1 > 128)) && signal="$(kill -l "$1" 2>/dev/null)"; then
        printf 'codice %s (segnale %s)\n' "$1" "$signal"
    else
        printf 'codice %s\n' "$1"
    fi
}

# unregister_app <TicMac.app>: removes the app from the LaunchServices database. Running a bundled
# executable registers its bundle there; call this only for copies in the scripts' own temporary
# folders, before deleting them.
unregister_app() {
    local lsregister=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister
    if [[ -d "$1" && -x "$lsregister" ]]; then
        "$lsregister" -u "$1" >/dev/null 2>&1 || true
    fi
}
