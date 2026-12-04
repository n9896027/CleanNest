#!/bin/bash
# Deterministically synchronize CleanNest release version, build number, SHA-256 checksums,
# and engineering proof counters into homebrew-tap/Casks/cleannest.rb and cleannest-site/src/content.ts.
# Eliminates manual copy/paste errors across release artifacts.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

SHASUMS_PATH=""
TAP_CASK_PATH=""
SITE_DIR=""
TEST_COUNT=""
COMPONENTS_COUNT=""
MCP_TOOL_COUNT=""
L10N_KEYS=""

usage() {
    cat <<'EOF'
Usage: scripts/sync-release-metadata.sh --shasums <SHA256SUMS> [options]
  --shasums <path>           Path to release SHA256SUMS file (required)
  --tap-cask <cleannest.rb>  Path to homebrew-tap/Casks/cleannest.rb
  --site-dir <app-dir>       Path to cleannest-site root directory (containing src/content.ts)
  --test-count <N>           Verified unit test count (e.g. 592)
  --components <M / M>       Verified Universal 2 signed component count (e.g. "6 / 6")
  --mcp-tools <N>            Verified read-only MCP tool count (e.g. 15)
  --l10n-keys <formatted>    Verified localization key count (e.g. "4,349")
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --shasums) SHASUMS_PATH="$2"; shift 2 ;;
        --tap-cask) TAP_CASK_PATH="$2"; shift 2 ;;
        --site-dir) SITE_DIR="$2"; shift 2 ;;
        --test-count) TEST_COUNT="$2"; shift 2 ;;
        --components) COMPONENTS_COUNT="$2"; shift 2 ;;
        --mcp-tools) MCP_TOOL_COUNT="$2"; shift 2 ;;
        --l10n-keys) L10N_KEYS="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ -n "$SHASUMS_PATH" && -f "$SHASUMS_PATH" ]] || { echo "Missing valid --shasums file: $SHASUMS_PATH" >&2; exit 1; }

VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
PKG_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.pkg"
ZIP_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.zip"

PKG_SHA="$(awk -v target="$PKG_NAME" '$2 == target || $2 == ("*" target) {print $1; exit}' "$SHASUMS_PATH")"
ZIP_SHA="$(awk -v target="$ZIP_NAME" '$2 == target || $2 == ("*" target) {print $1; exit}' "$SHASUMS_PATH")"

if [[ ! "$PKG_SHA" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Failed to extract valid 64-hex SHA-256 for $PKG_NAME from $SHASUMS_PATH" >&2
    exit 1
fi
if [[ ! "$ZIP_SHA" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Failed to extract valid 64-hex SHA-256 for $ZIP_NAME from $SHASUMS_PATH" >&2
    exit 1
fi

if [[ -n "$TAP_CASK_PATH" ]]; then
    [[ -f "$TAP_CASK_PATH" ]] || { echo "Tap cask not found: $TAP_CASK_PATH" >&2; exit 1; }
    python3 - "$TAP_CASK_PATH" "$VERSION" "$BUILD_NUMBER" "$PKG_SHA" <<'PY'
import re, sys
from pathlib import Path

cask_path = Path(sys.argv[1])
version, build, pkg_sha = sys.argv[2], sys.argv[3], sys.argv[4]
text = cask_path.read_text(encoding="utf-8")
text, n1 = re.subn(r'version\s+"[^"]+"', f'version "{version},{build}"', text, count=1)
text, n2 = re.subn(r'sha256\s+"[0-9a-f]{64}"', f'sha256 "{pkg_sha}"', text, count=1)
if n1 != 1 or n2 != 1:
    raise SystemExit(f"Unexpected replacement count in {cask_path}: version={n1}, sha256={n2}")
cask_path.write_text(text, encoding="utf-8")
print(f"Updated {cask_path}: version={version},{build} sha256={pkg_sha}")
PY
fi

if [[ -n "$SITE_DIR" ]]; then
    CONTENT_TS="$SITE_DIR/src/content.ts"
    [[ -f "$CONTENT_TS" ]] || { echo "Website content.ts not found: $CONTENT_TS" >&2; exit 1; }
    python3 - "$CONTENT_TS" "$VERSION" "$BUILD_NUMBER" "$PKG_SHA" "$ZIP_SHA" "$TEST_COUNT" "$COMPONENTS_COUNT" "$MCP_TOOL_COUNT" "$L10N_KEYS" <<'PY'
import re, sys
from pathlib import Path

content_ts = Path(sys.argv[1])
version, build, pkg_sha, zip_sha = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
test_count, components, mcp_tools, l10n_keys = sys.argv[6], sys.argv[7], sys.argv[8], sys.argv[9]

text = content_ts.read_text(encoding="utf-8")

def replace_field(src: str, key: str, val: str) -> str:
    if not val:
        return src
    out, n = re.subn(rf"({re.escape(key)}:\s*)'[^']*'", rf"\g<1>'{val}'", src, count=1)
    if n != 1:
        raise SystemExit(f"Failed to update {key} in {content_ts}")
    return out

text = replace_field(text, "version", version)
text = replace_field(text, "build", build)
text = replace_field(text, "pkgUrl", f"https://github.com/n9896027/CleanNest/releases/download/v{version}/CleanNest-{version}-{build}.pkg")
text = replace_field(text, "zipUrl", f"https://github.com/n9896027/CleanNest/releases/download/v{version}/CleanNest-{version}-{build}.zip")
text = replace_field(text, "releaseUrl", f"https://github.com/n9896027/CleanNest/releases/tag/v{version}")
text = replace_field(text, "verificationUrl", f"https://github.com/n9896027/CleanNest/blob/main/docs/VERIFICATION-{version}.md")
text = replace_field(text, "pkgSha", pkg_sha)
text = replace_field(text, "zipSha", zip_sha)
text = replace_field(text, "testCount", test_count)
text = replace_field(text, "componentsCount", components)
text = replace_field(text, "mcpToolCount", mcp_tools)
text = replace_field(text, "l10nKeys", l10n_keys)

content_ts.write_text(text, encoding="utf-8")
print(f"Updated {content_ts}: v{version} ({build}), pkgSha={pkg_sha[:12]}..., zipSha={zip_sha[:12]}...")
PY
fi
