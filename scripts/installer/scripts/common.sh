# Shared by the two top-level Installer scripts, from the signed Scripts archive.
umask 077
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
set -f

# The real UID check itself must never be injectable. A privileged installer
# always uses the system paths, even with a forged test environment.
SELF_UID=$(/usr/bin/id -u)
ROOT=
IS_SANDBOX=0
IS_USER_DOMAIN=0
if [ "$SELF_UID" = 0 ]; then
    [ "${CLEANNEST_PKG_TEST_SANDBOX:-}" != 1 ] || exit 1
elif [ "${CLEANNEST_PKG_TEST_SANDBOX:-}" = 1 ]; then
    IS_SANDBOX=1
    ROOT=${CLEANNEST_TEST_ROOT:?missing sandbox root}
    case "$ROOT" in /*) ;; *) exit 1 ;; esac
    [ "$ROOT" != / ] && [ -d "$ROOT" ] || exit 1
else
    IS_USER_DOMAIN=1
fi

CONSOLE_DEV="$ROOT/dev/console"
LAUNCHCTL="$ROOT/bin/launchctl"
SU="$ROOT/usr/bin/su"
ENV_BIN="$ROOT/usr/bin/env"
DSCL="$ROOT/usr/bin/dscl"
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
MKDIR="$ROOT/bin/mkdir"
MV="$ROOT/bin/mv"
RMDIR="$ROOT/bin/rmdir"
MKTEMP="$ROOT/usr/bin/mktemp"
DD="$ROOT/bin/dd"

APP_BUNDLE="$ROOT/Applications/CleanNest.app"
APP_EXEC="$APP_BUNDLE/Contents/MacOS/CleanNest"
STATE_DIR="$ROOT/var/run/com.zone.cleannest.pkg-upgrade"
STATE_FILE="$STATE_DIR/state"
CONSOLE_UID=
CONSOLE_USER=
CONSOLE_HOME=

log() { printf '[CleanNest %s] %s\n' "${0##*/}" "$*" >&2; }

is_digits() {
    case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

resolve_console_home() {
    if [ "$IS_SANDBOX" = 1 ]; then
        CONSOLE_HOME="$ROOT/UserHome"
        [ -d "$CONSOLE_HOME" ] && [ ! -L "$CONSOLE_HOME" ] || return 1
        return 0
    fi
    if [ "$SELF_UID" = "$CONSOLE_UID" ] && [ -n "${HOME:-}" ]; then
        case "$HOME" in /*)
            if [ -d "$HOME" ] && [ ! -L "$HOME" ] && [ "$("$STAT" -f '%u' "$HOME" 2>/dev/null)" = "$CONSOLE_UID" ]; then
                CONSOLE_HOME=${HOME%/}
                return 0
            fi
        ;; esac
    fi
    home_dir=$("$DSCL" . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null |
        "$AWK" 'NR==1 && $1=="NFSHomeDirectory:" { sub(/^NFSHomeDirectory:[[:space:]]*/, ""); print }') || return 1
    case "$home_dir" in /*) ;; *) return 1 ;; esac
    home_dir=${home_dir%/}
    [ -n "$home_dir" ] && [ -d "$home_dir" ] && [ ! -L "$home_dir" ] || return 1
    [ "$("$STAT" -f '%u' "$home_dir" 2>/dev/null)" = "$CONSOLE_UID" ] || return 1
    CONSOLE_HOME=$home_dir
}

console_session() {
    console=$("$STAT" -f '%u %Su' "$CONSOLE_DEV" 2>/dev/null) || return 1
    CONSOLE_UID=${console%% *}
    CONSOLE_USER=${console#* }
    is_digits "$CONSOLE_UID" && [ "$CONSOLE_UID" -ge 501 ] || return 1
    case "$CONSOLE_USER" in
        ''|-*|*[!A-Za-z0-9._-]*|root|loginwindow|_mbsetupuser) return 1 ;;
    esac
    [ "$("$ID" -u "$CONSOLE_USER" 2>/dev/null)" = "$CONSOLE_UID" ] || return 1
    "$LAUNCHCTL" print "gui/$CONSOLE_UID" >/dev/null 2>&1 || return 1
    resolve_console_home || return 1
}

configure_install_paths() {
    dest_arg=${1:-/Applications}
    if [ "$IS_USER_DOMAIN" != 1 ]; then
        return 0
    fi
    console_session || {
        log "User-domain install requires an active console GUI session"
        return 1
    }
    [ "$SELF_UID" = "$CONSOLE_UID" ] || {
        log "User-domain install UID ($SELF_UID) does not match console UID ($CONSOLE_UID)"
        return 1
    }
    dest_dir=${dest_arg%/}
    case "$dest_dir" in
        "$CONSOLE_HOME"|"$CONSOLE_HOME"/*) ;;
        *)
            log "Refusing user-domain install path outside user home: $dest_dir"
            return 1
            ;;
    esac
    case "/$dest_dir/" in
        *"/../"*)
            log "Refusing traversal path in user-domain install: $dest_dir"
            return 1
            ;;
    esac
    [ ! -L "$dest_dir" ] || {
        log "Refusing symlink destination directory: $dest_dir"
        return 1
    }
    APP_BUNDLE="$dest_dir/CleanNest.app"
    APP_EXEC="$APP_BUNDLE/Contents/MacOS/CleanNest"
    cache_root="$CONSOLE_HOME/Library/Caches"
    [ -d "$cache_root" ] && [ ! -L "$cache_root" ] || return 1
    cn_cache="$cache_root/CleanNest"
    updates_cache="$cn_cache/Updates"
    if [ ! -d "$cn_cache" ]; then "$MKDIR" -m 0700 "$cn_cache"; fi
    [ -d "$cn_cache" ] && [ ! -L "$cn_cache" ] && [ "$("$STAT" -f '%u' "$cn_cache")" = "$SELF_UID" ] || return 1
    if [ ! -d "$updates_cache" ]; then "$MKDIR" -m 0700 "$updates_cache"; fi
    [ -d "$updates_cache" ] && [ ! -L "$updates_cache" ] && [ "$("$STAT" -f '%u' "$updates_cache")" = "$SELF_UID" ] || return 1
    STATE_DIR="$updates_cache/.pkg-upgrade-state"
    STATE_FILE="$STATE_DIR/state"
}

secure_state_dir() {
    [ -d "$STATE_DIR" ] && [ ! -L "$STATE_DIR" ] &&
        [ "$("$STAT" -f '%u:%Lp' "$STATE_DIR" 2>/dev/null)" = "$SELF_UID:700" ]
}

# Run a command strictly as the console user without relying on sudo -n / sudoers.
run_as_console_user() {
    if [ "$IS_USER_DOMAIN" = 1 ]; then
        "$ENV_BIN" HOME="$CONSOLE_HOME" USER="$CONSOLE_USER" LOGNAME="$CONSOLE_USER" "$@"
    else
        "$ENV_BIN" HOME="$CONSOLE_HOME" USER="$CONSOLE_USER" LOGNAME="$CONSOLE_USER" SHELL="$SH" \
            "$SU" -m "$CONSOLE_USER" -c 'cmd=$1; shift; exec "$cmd" "$@"' _ "$@"
    fi
}

# Run a GUI-session command in the console user's Mach bootstrap namespace.
run_in_console_gui() {
    if [ "$IS_USER_DOMAIN" = 1 ]; then
        "$ENV_BIN" HOME="$CONSOLE_HOME" USER="$CONSOLE_USER" LOGNAME="$CONSOLE_USER" "$@"
    else
        "$LAUNCHCTL" asuser "$CONSOLE_UID" \
            "$ENV_BIN" HOME="$CONSOLE_HOME" USER="$CONSOLE_USER" LOGNAME="$CONSOLE_USER" SHELL="$SH" \
            "$SU" -m "$CONSOLE_USER" -c 'cmd=$1; shift; exec "$cmd" "$@"' _ "$@"
    fi
}

# Bounded polling on PID existence (not AppleEvent replies).
# Usage: wait_for_exit_limit <max_attempts> <pid> [pid...]
wait_for_exit_limit() {
    max_attempts=$1
    shift
    attempts=0
    while :; do
        alive=0
        for pid in "$@"; do
            is_digits "$pid" && [ "$pid" -gt 1 ] || return 1
            if "$KILL" -0 "$pid" 2>/dev/null; then alive=1; fi
        done
        [ "$alive" = 1 ] || return 0
        [ "$attempts" -lt "$max_attempts" ] || return 1
        "$SLEEP" 0.2 || return 1
        attempts=$((attempts + 1))
    done
}

wait_for_exit() {
    wait_for_exit_limit 50 "$@"
}

# Read-only inspection of ~/Library/Caches/CleanNest/Updates/relaunch-intent.json
# as the console user. Emits "<sourcePID> <launchMode>" when fresh and valid.
inspect_relaunch_intent_readonly() {
    run_as_console_user "$SH" -eu -c '
        expected_uid=$1
        stat=$2
        plutil=$3
        now=$4
        dd=$5
        case "$HOME" in /*) ;; *) exit 1 ;; esac
        base="$HOME/Library/Caches/CleanNest"
        updates="$base/Updates"
        for dir in "$HOME" "$HOME/Library" "$HOME/Library/Caches" "$base" "$updates"; do
            [ -d "$dir" ] && [ ! -L "$dir" ] || exit 1
        done
        [ "$("$stat" -f "%u:%Lp" "$updates")" = "$expected_uid:700" ] || exit 1
        file="$updates/relaunch-intent.json"
        [ -f "$file" ] && [ ! -L "$file" ] || exit 1
        [ "$("$stat" -f "%u:%Lp:%l" "$file")" = "$expected_uid:600:1" ] || exit 1
        [ "$("$stat" -f "%z" "$file")" -le 4096 ] || exit 1
        json=$("$dd" if="$file" bs=4097 count=1 2>/dev/null)
        case "$json" in "{"*"}") ;; *) exit 1 ;; esac
        extract() { printf "%s" "$json" | "$plutil" -extract "$1" raw -expect "$2" -o - -; }
        [ "$(extract schemaVersion integer)" = 1 ] || exit 1
        created=$(extract createdAtEpoch integer)
        ttl=$(extract ttlSeconds integer)
        pid=$(extract sourcePID integer)
        [ "$pid" -gt 0 ] && [ "$pid" -le 2147483647 ] || exit 1
        [ "$ttl" -gt 0 ] && [ "$ttl" -le 1800 ] || exit 1
        [ "$created" -gt 0 ] && [ "$created" -le "$now" ] && [ "$((now - created))" -lt "$ttl" ] || exit 1
        mode=$(extract launchMode string)
        case "$mode" in menubarOnly|window) ;; *) exit 1 ;; esac
        printf "%s %s" "$pid" "$mode"
    ' _ "$CONSOLE_UID" "$STAT" "$PLUTIL" "$("$DATE" +%s)" "$DD" 2>/dev/null
}

# Read-only inspection of ~/Library/Caches/CleanNest/Updates/active-write-lock.json
# as the console user. Emits "<pid> <operationSummary>" when fresh and valid.
inspect_active_write_lock() {
    run_as_console_user "$SH" -eu -c '
        expected_uid=$1
        stat=$2
        plutil=$3
        now=$4
        dd=$5
        case "$HOME" in /*) ;; *) exit 1 ;; esac
        base="$HOME/Library/Caches/CleanNest"
        updates="$base/Updates"
        for dir in "$HOME" "$HOME/Library" "$HOME/Library/Caches" "$base" "$updates"; do
            [ -d "$dir" ] && [ ! -L "$dir" ] || exit 1
        done
        [ "$("$stat" -f "%u:%Lp" "$updates")" = "$expected_uid:700" ] || exit 1
        file="$updates/active-write-lock.json"
        [ -f "$file" ] && [ ! -L "$file" ] || exit 1
        [ "$("$stat" -f "%u:%Lp:%l" "$file")" = "$expected_uid:600:1" ] || exit 1
        [ "$("$stat" -f "%z" "$file")" -le 4096 ] || exit 1
        json=$("$dd" if="$file" bs=4097 count=1 2>/dev/null)
        case "$json" in "{"*"}") ;; *) exit 1 ;; esac
        extract() { printf "%s" "$json" | "$plutil" -extract "$1" raw -expect "$2" -o - -; }
        [ "$(extract schemaVersion integer)" = 1 ] || exit 1
        created=$(extract createdAtEpoch integer)
        ttl=$(extract ttlSeconds integer)
        pid=$(extract pid integer)
        [ "$pid" -gt 1 ] && [ "$pid" -le 2147483647 ] || exit 1
        [ "$ttl" -gt 0 ] && [ "$ttl" -le 3600 ] || exit 1
        [ "$created" -gt 0 ] && [ "$created" -le "$now" ] && [ "$((now - created))" -lt "$ttl" ] || exit 1
        summary=$(extract operationSummary string)
        [ -n "$summary" ] || exit 1
        printf "%s %s" "$pid" "$summary"
    ' _ "$CONSOLE_UID" "$STAT" "$PLUTIL" "$("$DATE" +%s)" "$DD" 2>/dev/null
}

# Show a non-blocking, short-timeout desktop notice when GUI upgrade cannot proceed.
notify_console_user_guidance() {
    [ "${COMMAND_LINE_INSTALL:-0}" != 1 ] || return 0
    title=$1
    body=$2
    run_in_console_gui "$OSASCRIPT" -e '
        on run argv
            set alertTitle to item 1 of argv
            set alertBody to item 2 of argv
            try
                display notification alertBody with title alertTitle
            end try
            try
                tell application "System Events"
                    display alert alertTitle message alertBody as warning giving up after 10
                end tell
            end try
        end run
    ' "$title" "$body" </dev/null >/dev/null 2>&1 &
}
