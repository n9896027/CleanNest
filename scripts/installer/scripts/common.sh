# Shared by the two top-level Installer scripts, from the signed Scripts archive.
umask 077
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
set -f

# The real UID check itself must never be injectable. A privileged installer
# always uses the system paths, even with a forged test environment.
SELF_UID=$(/usr/bin/id -u)
ROOT=
if [ "$SELF_UID" = 0 ]; then
    [ "${CLEANNEST_PKG_TEST_SANDBOX:-}" != 1 ] || exit 1
else
    [ "${CLEANNEST_PKG_TEST_SANDBOX:-}" = 1 ] || exit 1
    ROOT=${CLEANNEST_TEST_ROOT:?missing sandbox root}
    case "$ROOT" in /*) ;; *) exit 1 ;; esac
    [ "$ROOT" != / ] && [ -d "$ROOT" ] || exit 1
fi
APP_BUNDLE="$ROOT/Applications/CleanNest.app"
APP_EXEC="$APP_BUNDLE/Contents/MacOS/CleanNest"
STATE_DIR="$ROOT/var/run/com.zone.cleannest.pkg-upgrade"
STATE_FILE="$STATE_DIR/state"
CONSOLE_DEV="$ROOT/dev/console"
LAUNCHCTL="$ROOT/bin/launchctl"
SUDO="$ROOT/usr/bin/sudo"
OPEN="$ROOT/usr/bin/open"
OSASCRIPT="$ROOT/usr/bin/osascript"
PGREP="$ROOT/usr/bin/pgrep"
PS="$ROOT/bin/ps"
KILL="$ROOT/bin/kill"
STAT="$ROOT/usr/bin/stat"
ID="$ROOT/usr/bin/id"
SLEEP="$ROOT/bin/sleep"
AWK="$ROOT/usr/bin/awk"
PLUTIL="$ROOT/usr/bin/plutil"
DATE="$ROOT/bin/date"
RM="$ROOT/bin/rm"
SH="$ROOT/bin/sh"

log() { printf '[CleanNest %s] %s\n' "${0##*/}" "$*" >&2; }

is_digits() {
    case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

console_session() {
    console=$("$STAT" -f '%u %Su' "$CONSOLE_DEV" 2>/dev/null) || return 1
    CONSOLE_UID=${console%% *}
    CONSOLE_USER=${console#* }
    is_digits "$CONSOLE_UID" && [ "$CONSOLE_UID" -ge 501 ] || return 1
    case "$CONSOLE_USER" in
        ''|-*|*[!A-Za-z0-9._-]*|root|loginwindow|_mbsetupuser) return 1 ;;
    esac
    [ "$("$ID" -u "$CONSOLE_USER")" = "$CONSOLE_UID" ] || return 1
    "$LAUNCHCTL" print "gui/$CONSOLE_UID" >/dev/null 2>&1
}

secure_state_dir() {
    [ -d "$STATE_DIR" ] && [ ! -L "$STATE_DIR" ] &&
        [ "$("$STAT" -f '%u:%Lp' "$STATE_DIR")" = "$SELF_UID:700" ]
}

# No escalations to force-quit. A cancelled quit or timeout keeps the old
# installation intact. PID existence, not an AppleEvent reply, is decisive.
wait_for_exit() {
    attempts=0
    while :; do
        alive=0
        for pid in "$@"; do
            is_digits "$pid" && [ "$pid" -gt 1 ] || return 1
            if "$KILL" -0 "$pid" 2>/dev/null; then alive=1; fi
        done
        [ "$alive" = 1 ] || return 0
        [ "$attempts" -lt 50 ] || return 1
        "$SLEEP" 0.2 || return 1
        attempts=$((attempts + 1))
    done
}
