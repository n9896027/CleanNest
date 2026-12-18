#!/bin/bash
# Deterministically synchronize CleanNest release version, build number, SHA-256 checksums,
# static mirror update manifest (`latest.json`), and engineering proof counters into
# homebrew-tap/Casks/cleannest.rb and cleannest-site.
# Eliminates manual copy/paste errors across release artifacts.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

SHASUMS_PATH=""
TAP_CASK_PATH=""
SITE_DIR=""
MANIFEST_OUT=""
NOTES_FILE=""
MIRROR_BASE_URL=""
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
  --manifest-out <path>      Output path for static edge update manifest JSON (latest.json)
  --notes-file <path>        Release notes Markdown file (default: extract from CHANGELOG.md)
  --mirror-base-url <url>    HTTPS mirror origin (e.g. https://dl.cleannest.si); omit to keep GitHub download URLs
  --use-mirror               Alias for --mirror-base-url https://dl.cleannest.si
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
        --manifest-out) MANIFEST_OUT="$2"; shift 2 ;;
        --notes-file) NOTES_FILE="$2"; shift 2 ;;
        --mirror-base-url) MIRROR_BASE_URL="${2%/}"; shift 2 ;;
        --use-mirror) MIRROR_BASE_URL="https://dl.cleannest.si"; shift ;;
        --test-count) TEST_COUNT="$2"; shift 2 ;;
        --components) COMPONENTS_COUNT="$2"; shift 2 ;;
        --mcp-tools) MCP_TOOL_COUNT="$2"; shift 2 ;;
        --l10n-keys) L10N_KEYS="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ -n "$SHASUMS_PATH" && -f "$SHASUMS_PATH" ]] || { echo "Missing valid --shasums file: $SHASUMS_PATH" >&2; exit 1; }
if [[ -n "$MIRROR_BASE_URL" && "$MIRROR_BASE_URL" != "https://dl.cleannest.si" ]]; then
    echo "Invalid --mirror-base-url (must be https://dl.cleannest.si)" >&2
    exit 1
fi

SHASUMS_DIR="$(cd "$(dirname "$SHASUMS_PATH")" && pwd)"
VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "Invalid version/build in Info.plist" >&2; exit 1; }
for count in "$TEST_COUNT" "$MCP_TOOL_COUNT" "$L10N_KEYS"; do
    [[ -z "$count" || "$count" =~ ^([0-9]+|[0-9]{1,3}(,[0-9]{3})+)$ ]] || { echo "Invalid numeric counter: $count" >&2; exit 1; }
done
[[ -z "$COMPONENTS_COUNT" || "$COMPONENTS_COUNT" =~ ^([0-9]+|[0-9]{1,3}(,[0-9]{3})+|[0-9]+\ /\ [0-9]+)$ ]] || { echo "Invalid components counter: $COMPONENTS_COUNT" >&2; exit 1; }
PKG_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.pkg"
ZIP_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.zip"
PKG_PATH="${SHASUMS_DIR}/${PKG_NAME}"

for name in "$PKG_NAME" "$ZIP_NAME"; do
    [[ "$(awk -v target="$name" '$2 == target || $2 == ("*" target) {n++} END {print n+0}' "$SHASUMS_PATH")" == 1 ]] \
        || { echo "Expected unique SHA256SUMS entry for $name" >&2; exit 1; }
done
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

verify_asset_digest() {
    local asset="$1" expected="$2" actual
    [[ -s "$asset" ]] || { echo "Missing release asset: $asset" >&2; exit 1; }
    actual="$(shasum -a 256 "$asset" | awk '{print $1}')"
    [[ "$actual" == "$expected" ]] || { echo "SHA-256 mismatch: $asset" >&2; exit 1; }
}
verify_asset_digest "$PKG_PATH" "$PKG_SHA"
verify_asset_digest "$SHASUMS_DIR/$ZIP_NAME" "$ZIP_SHA"

GITHUB_DOWNLOAD_BASE="https://github.com/n9896027/CleanNest/releases/download/v${VERSION}"
PRIMARY_DOWNLOAD_BASE="${MIRROR_BASE_URL:+${MIRROR_BASE_URL}/releases/download/v${VERSION}}"
PRIMARY_DOWNLOAD_BASE="${PRIMARY_DOWNLOAD_BASE:-$GITHUB_DOWNLOAD_BASE}"

write_manifest() {
    local target_path="$1"
    mkdir -p "$(dirname "$target_path")"
    python3 - "$target_path" "$VERSION" "$BUILD_NUMBER" "$PKG_NAME" "$PKG_SHA" "$PKG_PATH" "$MIRROR_BASE_URL" "$NOTES_FILE" "$PROJECT_DIR/CHANGELOG.md" <<'PY'
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

out_path = Path(sys.argv[1])
version, build, pkg_name, pkg_sha = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
pkg_path = Path(sys.argv[6])
mirror_base = sys.argv[7].strip().rstrip("/")
notes_file = sys.argv[8].strip()
changelog_path = Path(sys.argv[9])

if not pkg_path.is_file():
    raise SystemExit(f"Installer package required alongside SHA256SUMS to emit manifest: {pkg_path}")
pkg_size = pkg_path.stat().st_size
if pkg_size <= 0:
    raise SystemExit(f"Invalid installer byte size ({pkg_size}) for {pkg_path}")

body = ""
if notes_file:
    body = Path(notes_file).read_text(encoding="utf-8").strip()
elif changelog_path.is_file():
    changelog_text = changelog_path.read_text(encoding="utf-8")
    pattern = re.compile(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)", re.MULTILINE | re.DOTALL)
    m = pattern.search(changelog_text)
    if m:
        body = m.group(1).strip()
if not body:
    body = f"CleanNest v{version} (Build {build})"
body = body[:12000]

github_pkg_url = f"https://github.com/n9896027/CleanNest/releases/download/v{version}/{pkg_name}"
if mirror_base:
    primary_pkg_url = f"{mirror_base}/releases/download/v{version}/{pkg_name}"
    fallback_urls = [github_pkg_url]
else:
    primary_pkg_url = github_pkg_url
    fallback_urls = [f"https://dl.cleannest.si/releases/download/v{version}/{pkg_name}"]

payload = {
    "tag_name": f"v{version}",
    "name": f"CleanNest v{version}",
    "body": body,
    "html_url": f"https://github.com/n9896027/CleanNest/releases/tag/v{version}",
    "draft": False,
    "prerelease": False,
    "published_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "assets": [
        {
            "name": pkg_name,
            "state": "uploaded",
            "size": pkg_size,
            "digest": f"sha256:{pkg_sha}",
            "browser_download_url": primary_pkg_url,
            "fallback_download_urls": fallback_urls,
        }
    ],
}

out_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Wrote static update manifest {out_path}: v{version} ({build}), size={pkg_size}, primary={primary_pkg_url}")
PY
}

if [[ -n "$MANIFEST_OUT" ]]; then
    write_manifest "$MANIFEST_OUT"
fi

if [[ -n "$TAP_CASK_PATH" ]]; then
    [[ -f "$TAP_CASK_PATH" ]] || { echo "Tap cask not found: $TAP_CASK_PATH" >&2; exit 1; }
    python3 - "$TAP_CASK_PATH" "$VERSION" "$BUILD_NUMBER" "$PKG_SHA" "$MIRROR_BASE_URL" <<'PY'
import re, sys
from pathlib import Path

cask_path = Path(sys.argv[1])
version, build, pkg_sha, mirror_base = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5].strip().rstrip("/")
text = cask_path.read_text(encoding="utf-8")
text, n1 = re.subn(r'version\s+"[^"]+"', f'version "{version},{build}"', text, count=1)
text, n2 = re.subn(r'sha256\s+"[0-9a-f]{64}"', f'sha256 "{pkg_sha}"', text, count=1)
if mirror_base:
    mirror_tpl = f'{mirror_base}/releases/download/v#{{version.csv.first}}/CleanNest-#{{version.csv.first}}-#{{version.csv.second}}.pkg'
    text, n3 = re.subn(r'(\n\s*url\s+)"[^"]+"', rf'\1"{mirror_tpl}"', text, count=1)
    if n3 != 1:
        raise SystemExit(f"Failed to update url in {cask_path}")
if n1 != 1 or n2 != 1:
    raise SystemExit(f"Unexpected replacement count in {cask_path}: version={n1}, sha256={n2}")
cask_path.write_text(text, encoding="utf-8")
print(f"Updated {cask_path}: version={version},{build} sha256={pkg_sha}")
PY
fi

if [[ -n "$SITE_DIR" ]]; then
    CONTENT_TS="$SITE_DIR/src/content.ts"
    [[ -f "$CONTENT_TS" ]] || { echo "Website content.ts not found: $CONTENT_TS" >&2; exit 1; }
    python3 - "$CONTENT_TS" "$VERSION" "$BUILD_NUMBER" "$PKG_SHA" "$ZIP_SHA" "$PRIMARY_DOWNLOAD_BASE" "$TEST_COUNT" "$COMPONENTS_COUNT" "$MCP_TOOL_COUNT" "$L10N_KEYS" <<'PY'
import re, sys
from pathlib import Path

content_ts = Path(sys.argv[1])
version, build, pkg_sha, zip_sha, download_base = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6].rstrip("/")
test_count, components, mcp_tools, l10n_keys = sys.argv[7], sys.argv[8], sys.argv[9], sys.argv[10]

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
text = replace_field(text, "pkgUrl", f"{download_base}/CleanNest-{version}-{build}.pkg")
text = replace_field(text, "zipUrl", f"{download_base}/CleanNest-{version}-{build}.zip")
text = replace_field(text, "releaseUrl", f"https://github.com/n9896027/CleanNest/releases/tag/v{version}")
text = replace_field(text, "verificationUrl", f"https://github.com/n9896027/CleanNest/blob/v{version}/docs/VERIFICATION-{version}.md")
text = replace_field(text, "pkgSha", pkg_sha)
text = replace_field(text, "zipSha", zip_sha)
text = replace_field(text, "testCount", test_count)
text = replace_field(text, "componentsCount", components)
text = replace_field(text, "mcpToolCount", mcp_tools)
text = replace_field(text, "l10nKeys", l10n_keys)

content_ts.write_text(text, encoding="utf-8")
print(f"Updated {content_ts}: v{version} ({build}), pkgUrl={download_base}/CleanNest-{version}-{build}.pkg")
PY

    write_manifest "$SITE_DIR/public/releases/latest.json"
    RULES_ZIP="${SHASUMS_DIR}/CleanNestAgentRules.zip"
    if [[ -f "$RULES_ZIP" ]]; then
        RULES_SIZE="$(stat -f%z "$RULES_ZIP")"
        if (( RULES_SIZE > 0 && RULES_SIZE <= 2097152 )); then
            mkdir -p "$SITE_DIR/public/releases"
            cp -f "$RULES_ZIP" "$SITE_DIR/public/releases/CleanNestAgentRules.zip"
            echo "Copied CleanNestAgentRules.zip ($RULES_SIZE bytes) to $SITE_DIR/public/releases/CleanNestAgentRules.zip"
        else
            echo "Skipping CleanNestAgentRules.zip copy: invalid size $RULES_SIZE" >&2
        fi
    fi
fi
