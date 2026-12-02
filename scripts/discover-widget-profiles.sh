#!/bin/bash
# Auto-discover and validate matching macOS Provisioning Profiles for
# CleanNest (com.zone.cleannest) and CleanNestWidgets (com.zone.cleannest.widgets).
# Never reads private keys, keychain passwords, or credentials — only CMS profile metadata.
set -euo pipefail

TEAM_ID="${CLEANNEST_WIDGET_TEAM_ID:-NC33STD88A}"
APP_BUNDLE_ID="${CLEANNEST_BUNDLE_ID:-com.zone.cleannest}"
WIDGET_BUNDLE_ID="${CLEANNEST_WIDGET_BUNDLE_ID:-com.zone.cleannest.widgets}"
REQUIRE_DEVELOPER_ID=0

for arg in "$@"; do
    case "$arg" in
        --require-developer-id)
            REQUIRE_DEVELOPER_ID=1
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

SEARCH_DIRS=()
if [[ -n "${CLEANNEST_PROVISION_PROFILE_SEARCH_DIR:-}" ]]; then
    SEARCH_DIRS+=("$CLEANNEST_PROVISION_PROFILE_SEARCH_DIR")
else
    SEARCH_DIRS+=(
        "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
        "$HOME/Library/MobileDevice/Provisioning Profiles"
    )
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cleannest-profile-scan.XXXXXX")"
trap 'rm -rf -- "$TMP_DIR"' EXIT

BEST_APP_PROFILE=""
BEST_APP_CREATED=0
BEST_APP_GROUP=""

BEST_WIDGET_PROFILE=""
BEST_WIDGET_CREATED=0
BEST_WIDGET_GROUP=""

NOW_EPOCH="$(date +%s)"

iso_to_epoch() {
    python3 -c '
import datetime, sys
raw = sys.argv[1].strip()
try:
    dt = datetime.datetime.fromisoformat(raw.replace("Z", "+00:00"))
    print(int(dt.timestamp()))
except Exception:
    print(0)
' "$1" 2>/dev/null || echo 0
}

idx=0
for dir in "${SEARCH_DIRS[@]}"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r -d '' profile; do
        idx=$((idx + 1))
        plist="$TMP_DIR/p-$idx.plist"
        if ! security cms -D -i "$profile" > "$plist" 2>/dev/null; then
            continue
        fi
        if ! plutil -lint "$plist" >/dev/null 2>&1; then
            continue
        fi

        prof_team="$(plutil -extract 'TeamIdentifier.0' raw -o - "$plist" 2>/dev/null || true)"
        [[ "$prof_team" == "$TEAM_ID" ]] || continue

        exp_raw="$(plutil -extract 'ExpirationDate' raw -o - "$plist" 2>/dev/null || true)"
        exp_epoch="$(iso_to_epoch "$exp_raw")"
        if [[ "$exp_epoch" -le "$NOW_EPOCH" ]]; then
            continue
        fi

        if [[ "$REQUIRE_DEVELOPER_ID" == "1" ]]; then
            provisions_all="$(plutil -extract 'ProvisionsAllDevices' raw -o - "$plist" 2>/dev/null || echo "false")"
            [[ "$provisions_all" == "true" ]] || continue
        fi

        app_ident="$(plutil -extract 'Entitlements.com\.apple\.application-identifier' raw -o - "$plist" 2>/dev/null || true)"
        created_raw="$(plutil -extract 'CreationDate' raw -o - "$plist" 2>/dev/null || true)"
        created_epoch="$(iso_to_epoch "$created_raw")"
        group_id="$(plutil -extract 'Entitlements.com\.apple\.security\.application-groups.0' raw -o - "$plist" 2>/dev/null || true)"

        if [[ "$app_ident" == "${TEAM_ID}.${APP_BUNDLE_ID}" ]]; then
            if [[ -z "$BEST_APP_PROFILE" || "$created_epoch" -ge "$BEST_APP_CREATED" ]]; then
                BEST_APP_PROFILE="$profile"
                BEST_APP_CREATED="$created_epoch"
                BEST_APP_GROUP="$group_id"
            fi
        elif [[ "$app_ident" == "${TEAM_ID}.${WIDGET_BUNDLE_ID}" ]]; then
            if [[ -z "$BEST_WIDGET_PROFILE" || "$created_epoch" -ge "$BEST_WIDGET_CREATED" ]]; then
                BEST_WIDGET_PROFILE="$profile"
                BEST_WIDGET_CREATED="$created_epoch"
                BEST_WIDGET_GROUP="$group_id"
            fi
        fi
    done < <(find "$dir" -maxdepth 1 -type f -name '*.provisionprofile' -print0 2>/dev/null)
done

if [[ -z "$BEST_APP_PROFILE" || -z "$BEST_WIDGET_PROFILE" ]]; then
    exit 1
fi

if [[ -n "$BEST_APP_GROUP" || -n "$BEST_WIDGET_GROUP" ]]; then
    if [[ "$BEST_APP_GROUP" != "$BEST_WIDGET_GROUP" ]]; then
        echo "Discovered profiles have mismatched App Groups ($BEST_APP_GROUP vs $BEST_WIDGET_GROUP)" >&2
        exit 1
    fi
fi

printf 'APP_PROFILE=%s\n' "$BEST_APP_PROFILE"
printf 'WIDGET_PROFILE=%s\n' "$BEST_WIDGET_PROFILE"
printf 'APP_GROUP=%s\n' "$BEST_APP_GROUP"
