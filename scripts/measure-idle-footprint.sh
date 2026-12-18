#!/bin/bash
# Measure CleanNest physical footprint, CoreAnimation dirty memory, Malloc dirty memory,
# RSS, and WindowServer window counts over time for A/B regression & soak verification.
set -euo pipefail

PID=""
BUNDLE_PATH=""
LAUNCH_MENUBAR_ONLY=0
CLOSE_MAIN_AFTER_SEC=0
INTERVAL_SEC=10
SAMPLES=6
OUTPUT_TSV=""
ENFORCE_BUDGET=0
STEADY_FOOTPRINT_BUDGET_KB=256000
PEAK_RSS_BUDGET_KB=524288

usage() {
    cat <<'EOF'
Usage: scripts/measure-idle-footprint.sh [options]
  --pid <PID>                     Attach to an existing CleanNest process (leaves it running)
  --bundle <App.app>              Launch a fresh CleanNest.app bundle and terminate it on exit
  --menubar-only                  Launch --bundle with --menubar-only
  --close-main-after <seconds>    Close main window (orderOut/performClose) after N seconds
  --interval <seconds>            Sampling interval in seconds (default: 10)
  --samples <count>               Number of samples to collect (default: 6)
  --output <path.tsv>             Write TSV samples to file (also echoed to stdout)
  --enforce-budget                Fail at >=50 MiB phys footprint in menu-bar-only samples;
                                  otherwise fail at >250 MiB steady footprint or >512 MiB peak RSS
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --pid) PID="$2"; shift 2 ;;
        --bundle) BUNDLE_PATH="$2"; shift 2 ;;
        --menubar-only) LAUNCH_MENUBAR_ONLY=1; shift ;;
        --close-main-after) CLOSE_MAIN_AFTER_SEC="$2"; shift 2 ;;
        --interval) INTERVAL_SEC="$2"; shift 2 ;;
        --samples) SAMPLES="$2"; shift 2 ;;
        --output) OUTPUT_TSV="$2"; shift 2 ;;
        --enforce-budget) ENFORCE_BUDGET=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ "$SAMPLES" =~ ^[1-9][0-9]*$ ]] || { echo "Invalid --samples" >&2; exit 1; }

OWNED_PID=""
cleanup() {
    if [[ -n "$OWNED_PID" ]] && kill -0 "$OWNED_PID" 2>/dev/null; then
        kill -TERM "$OWNED_PID" 2>/dev/null || true
        sleep 1
        kill -KILL "$OWNED_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

if [[ -n "$BUNDLE_PATH" ]]; then
    EXEC_PATH="$BUNDLE_PATH/Contents/MacOS/CleanNest"
    if [[ ! -x "$EXEC_PATH" ]]; then
        echo "Executable not found: $EXEC_PATH" >&2
        exit 1
    fi
    ARGS=()
    if [[ "$LAUNCH_MENUBAR_ONLY" == "1" ]]; then
        ARGS+=("--menubar-only")
    fi
    "$EXEC_PATH" "${ARGS[@]+"${ARGS[@]}"}" >/dev/null 2>&1 &
    OWNED_PID="$!"
    PID="$OWNED_PID"
    sleep 3
fi

if [[ -z "$PID" ]] || ! kill -0 "$PID" 2>/dev/null; then
    echo "Valid running PID or --bundle is required." >&2
    exit 1
fi

if [[ -n "$OUTPUT_TSV" ]]; then
    mkdir -p "$(dirname "$OUTPUT_TSV")"
    : > "$OUTPUT_TSV"
fi

emit_line() {
    printf '%s\n' "$1"
    if [[ -n "$OUTPUT_TSV" ]]; then
        printf '%s\n' "$1" >> "$OUTPUT_TSV"
    fi
}

to_kb() {
    python3 -c '
import re, sys
raw = sys.argv[1].strip()
m = re.match(r"^([0-9]+(?:\.[0-9]+)?)\s*([BKMGT]?)(?:B)?$", raw, re.I)
if not m:
    print(0); sys.exit(0)
val = float(m.group(1))
unit = m.group(2).upper()
scale = {"": 1/1024, "B": 1/1024, "K": 1, "M": 1024, "G": 1024*1024, "T": 1024*1024*1024}[unit]
print(int(round(val * scale)))
' "$1" 2>/dev/null || echo 0
}

physical_footprint_kb() {
    swift -e '
import Darwin
guard CommandLine.arguments.count > 1, let pid = Int32(CommandLine.arguments[1]) else { exit(1) }
var usage = rusage_info_v4()
let result = withUnsafeMutablePointer(to: &usage) { pointer in
    pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
    }
}
guard result == 0, usage.ri_phys_footprint >= 1024 else { exit(1) }
print(usage.ri_phys_footprint / 1024)
' "$1"
}

count_windows() {
    swift -e '
import CoreGraphics
import Foundation
let pid = Int32(CommandLine.arguments[1]) ?? 0
let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
var total = 0
var onscreen = 0
for w in all where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
    total += 1
    if (w[kCGWindowIsOnscreen as String] as? Int ?? 0) != 0 {
        onscreen += 1
    }
}
print("\(onscreen)\t\(total)")
' "$1" 2>/dev/null || printf '0\t0\n'
}

emit_line "$(printf 'timestamp_utc\telapsed_sec\tpid\trss_kb\tfootprint_kb\tcore_animation_kb\tmalloc_kb\tonscreen_windows\ttotal_windows')"

START_EPOCH="$(date +%s)"
CLOSED_MAIN=0
FIRST_FOOTPRINT_KB=0
LAST_FOOTPRINT_KB=0
PEAK_RSS_KB=0
PEAK_FOOTPRINT_KB=0
LAST_CA_KB=0

for ((i = 1; i <= SAMPLES; i++)); do
    NOW_EPOCH="$(date +%s)"
    ELAPSED=$((NOW_EPOCH - START_EPOCH))

    if [[ "$CLOSE_MAIN_AFTER_SEC" -gt 0 && "$CLOSED_MAIN" == "0" && "$ELAPSED" -ge "$CLOSE_MAIN_AFTER_SEC" ]]; then
        osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click (first button of window 1 whose subrole is \"AXCloseButton\")" >/dev/null 2>&1 || true
        CLOSED_MAIN=1
        sleep 2
    fi

    if ! kill -0 "$PID" 2>/dev/null; then
        echo "Process $PID exited prematurely at sample $i" >&2
        exit 1
    fi

    TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    RSS_KB="$(ps -o rss= -p "$PID" | tr -d ' ')"
    RSS_KB="${RSS_KB:-0}"

    if (( LAUNCH_MENUBAR_ONLY )); then
        FP_KB="$(physical_footprint_kb "$PID")" || { echo "No valid physical footprint" >&2; exit 1; }
        [[ "$FP_KB" =~ ^[1-9][0-9]*$ ]] || exit 1
        CA_KB=-1
        MALLOC_KB=-1
    else
        FP_OUT="$(footprint "$PID" 2>/dev/null || true)"
        FP_RAW="$(printf '%s\n' "$FP_OUT" | sed -n 's/.*Footprint: \([0-9.][0-9.]* [A-Za-z]*\).*/\1/p' | head -n 1)"
        if [[ -z "$FP_RAW" ]]; then
            FP_RAW="$(printf '%s\n' "$FP_OUT" | awk '/phys_footprint:/ {print $2$3; exit}')"
        fi
        FP_KB="$(to_kb "${FP_RAW:-0K}")"

        VMMAP_SUM="$(vmmap -summary "$PID" 2>/dev/null || true)"
        CA_RAW="$(printf '%s\n' "$VMMAP_SUM" | awk '/^CoreAnimation / {print $4; exit}')"
        CA_KB="$(to_kb "${CA_RAW:-0K}")"
        MALLOC_RAW="$(printf '%s\n' "$VMMAP_SUM" | awk '/^TOTAL/ {vals[NR]=$4} END {for (k in vals) last=vals[k]; print last}')"
        MALLOC_KB="$(to_kb "${MALLOC_RAW:-0K}")"
    fi

    WIN_COUNTS="$(count_windows "$PID")"
    ONSCREEN_WIN="$(printf '%s' "$WIN_COUNTS" | cut -f1)"
    TOTAL_WIN="$(printf '%s' "$WIN_COUNTS" | cut -f2)"

    emit_line "$(printf '%s\t%d\t%s\t%s\t%d\t%d\t%d\t%s\t%s' "$TS" "$ELAPSED" "$PID" "$RSS_KB" "$FP_KB" "$CA_KB" "$MALLOC_KB" "$ONSCREEN_WIN" "$TOTAL_WIN")"

    if [[ "$i" == "1" ]]; then
        FIRST_FOOTPRINT_KB="$FP_KB"
    fi
    LAST_FOOTPRINT_KB="$FP_KB"
    if (( FP_KB > PEAK_FOOTPRINT_KB )); then PEAK_FOOTPRINT_KB="$FP_KB"; fi
    LAST_CA_KB="$CA_KB"
    if [[ "$RSS_KB" -gt "$PEAK_RSS_KB" ]]; then
        PEAK_RSS_KB="$RSS_KB"
    fi

    if [[ "$i" -lt "$SAMPLES" ]]; then
        sleep "$INTERVAL_SEC"
    fi
done

TOTAL_ELAPSED=$(( $(date +%s) - START_EPOCH ))
DELTA_KB=$(( LAST_FOOTPRINT_KB - FIRST_FOOTPRINT_KB ))
if [[ "$TOTAL_ELAPSED" -gt 0 ]]; then
    SLOPE_MB_H="$(python3 -c "print(f'{($DELTA_KB / 1024.0) / ($TOTAL_ELAPSED / 3600.0):.1f}')")"
else
    SLOPE_MB_H="0.0"
fi

echo "# Summary: start_footprint=${FIRST_FOOTPRINT_KB}KB end_footprint=${LAST_FOOTPRINT_KB}KB delta=${DELTA_KB}KB core_animation=${LAST_CA_KB}KB peak_rss=${PEAK_RSS_KB}KB slope=${SLOPE_MB_H}MB/h" >&2

if [[ "$ENFORCE_BUDGET" == "1" ]]; then
    if [[ "$PEAK_RSS_KB" -gt "$PEAK_RSS_BUDGET_KB" ]]; then
        echo "FAIL: peak RSS ${PEAK_RSS_KB}KB exceeds budget ${PEAK_RSS_BUDGET_KB}KB" >&2
        exit 1
    fi
    if (( LAUNCH_MENUBAR_ONLY && PEAK_FOOTPRINT_KB >= 50 * 1024 )); then
        echo "FAIL: menu-bar-only physical footprint must stay below 50 MiB" >&2
        exit 1
    fi
    if [[ "$LAST_FOOTPRINT_KB" -gt "$STEADY_FOOTPRINT_BUDGET_KB" ]]; then
        echo "FAIL: steady footprint ${LAST_FOOTPRINT_KB}KB exceeds budget ${STEADY_FOOTPRINT_BUDGET_KB}KB" >&2
        exit 1
    fi
fi
