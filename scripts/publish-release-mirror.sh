#!/bin/bash
# Verify signed/notarized CleanNest release artifacts locally, then upload them
# to Cloudflare R2 (`cleannest-releases` -> custom domain https://dl.cleannest.si)
# in safe dependency order (immutable binaries first, mutable `latest.json` last).

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

INSTALLER_DIR="${PROJECT_DIR}/build/installer"
BUCKET="cleannest-releases"
MANIFEST_PATH=""
DRY_RUN=0
EXPECTED_TEAM_ID="NC33STD88A"

usage() {
    cat <<'EOF'
Usage: scripts/publish-release-mirror.sh [options]
  --installer-dir <dir>   Directory holding CleanNest-<ver>-<build>.pkg, .zip, and SHA256SUMS
  --bucket <name>         Cloudflare R2 bucket name (default: cleannest-releases)
  --manifest <path>       Path to validated latest.json (default: <installer-dir>/latest.json)
  --dry-run               Validate all signatures, checksums, and upload plan without mutating R2
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --installer-dir) INSTALLER_DIR="$2"; shift 2 ;;
        --bucket) BUCKET="$2"; shift 2 ;;
        --manifest) MANIFEST_PATH="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
PKG_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.pkg"
ZIP_NAME="CleanNest-${VERSION}-${BUILD_NUMBER}.zip"
PKG_PATH="${INSTALLER_DIR}/${PKG_NAME}"
ZIP_PATH="${INSTALLER_DIR}/${ZIP_NAME}"
SHASUMS_PATH="${INSTALLER_DIR}/SHA256SUMS"
RULES_PATH="${INSTALLER_DIR}/CleanNestAgentRules.zip"
MANIFEST_PATH="${MANIFEST_PATH:-${INSTALLER_DIR}/latest.json}"

fail() { echo "Mirror publish aborted: $*" >&2; exit 1; }

[[ -f "$PKG_PATH" ]] || fail "Missing installer package: $PKG_PATH"
[[ -f "$ZIP_PATH" ]] || fail "Missing zip archive: $ZIP_PATH"
[[ -f "$SHASUMS_PATH" ]] || fail "Missing SHA256SUMS: $SHASUMS_PATH"

if [[ ! -f "$MANIFEST_PATH" ]]; then
    "$PROJECT_DIR/scripts/sync-release-metadata.sh" \
        --shasums "$SHASUMS_PATH" \
        --use-mirror \
        --manifest-out "$MANIFEST_PATH"
fi

PKG_SHA="$(shasum -a 256 "$PKG_PATH" | awk '{print $1}')"
ZIP_SHA="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
RECORDED_PKG_SHA="$(awk -v target="$PKG_NAME" '$2 == target || $2 == ("*" target) {print $1; exit}' "$SHASUMS_PATH")"
RECORDED_ZIP_SHA="$(awk -v target="$ZIP_NAME" '$2 == target || $2 == ("*" target) {print $1; exit}' "$SHASUMS_PATH")"

[[ "$PKG_SHA" == "$RECORDED_PKG_SHA" ]] || fail "SHA256SUMS mismatch for $PKG_NAME"
[[ "$ZIP_SHA" == "$RECORDED_ZIP_SHA" ]] || fail "SHA256SUMS mismatch for $ZIP_NAME"

# Fail-closed signature & Gatekeeper checks before uploading binaries
SIG_OUT="$(pkgutil --check-signature "$PKG_PATH" 2>&1)" || fail "pkgutil --check-signature failed on $PKG_PATH"
printf '%s\n' "$SIG_OUT" | grep -Fq "Developer ID Installer" || fail "Installer missing Developer ID Installer signature"
printf '%s\n' "$SIG_OUT" | grep -Fq "(${EXPECTED_TEAM_ID})" || fail "Installer Team ID is not ${EXPECTED_TEAM_ID}"
spctl --assess --type install "$PKG_PATH" >/dev/null 2>&1 || fail "spctl Gatekeeper assessment failed on $PKG_PATH"

python3 -I - "$MANIFEST_PATH" "$VERSION" "$PKG_NAME" "$PKG_SHA" "$(stat -f%z "$PKG_PATH")" <<'PY'
import json
import sys
from pathlib import Path

manifest_path, version, pkg_name, pkg_sha, pkg_size = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5])
data = json.loads(Path(manifest_path).read_text(encoding="utf-8"))
assert data.get("tag_name") == f"v{version}", f"tag_name mismatch: {data.get('tag_name')}"
assert data.get("draft") is False and data.get("prerelease") is False, "Manifest must not be draft/prerelease"
pkg_assets = [a for a in data.get("assets", []) if a.get("name", "").lower().endswith(".pkg")]
assert len(pkg_assets) == 1, f"Expected exactly 1 .pkg asset, got {len(pkg_assets)}"
asset = pkg_assets[0]
assert asset["name"] == pkg_name, f"Asset name mismatch: {asset['name']}"
assert asset["state"] == "uploaded", f"Invalid state: {asset['state']}"
assert int(asset["size"]) == pkg_size, f"Size mismatch: {asset['size']} != {pkg_size}"
assert asset["digest"] == f"sha256:{pkg_sha}", "Digest mismatch vs local pkg"
asset_path = f"/releases/download/v{version}/{pkg_name}"
assert asset.get("browser_download_url") == f"https://dl.cleannest.si{asset_path}", "Unexpected mirror URL"
assert asset.get("fallback_download_urls") == [
    f"https://github.com/n9896027/CleanNest{asset_path}"
], "Unexpected GitHub fallback URL"
print(f"Verified manifest {manifest_path}: v{version}, pkg={pkg_name}, size={pkg_size}")
PY

put_object() {
    local key="$1"
    local src="$2"
    local cache_control="$3"
    local content_type="$4"
    if (( DRY_RUN )); then
        echo "[dry-run] npx wrangler r2 object put ${BUCKET}/${key} --file ${src} --remote --cache-control '${cache_control}' --content-type '${content_type}'"
        return 0
    fi
    npx wrangler r2 object put "${BUCKET}/${key}" \
        --file "$src" \
        --remote \
        --cache-control "$cache_control" \
        --content-type "$content_type"
}

IMMUTABLE_CACHE="public, max-age=31536000, immutable"
PREFIX="releases/download/v${VERSION}"

# Upload immutable versioned artifacts BEFORE updating mutable pointers.
put_object "${PREFIX}/${PKG_NAME}" "$PKG_PATH" "$IMMUTABLE_CACHE" "application/x-newton-compatible-pkg"
put_object "${PREFIX}/${ZIP_NAME}" "$ZIP_PATH" "$IMMUTABLE_CACHE" "application/zip"
put_object "${PREFIX}/SHA256SUMS" "$SHASUMS_PATH" "$IMMUTABLE_CACHE" "text/plain; charset=utf-8"

if [[ -f "$RULES_PATH" ]]; then
    RULES_SIZE="$(stat -f%z "$RULES_PATH")"
    if (( RULES_SIZE > 0 && RULES_SIZE <= 2097152 )); then
        put_object "releases/latest/download/CleanNestAgentRules.zip" "$RULES_PATH" "public, max-age=300, must-revalidate" "application/zip"
    else
        fail "CleanNestAgentRules.zip exceeds 2 MB limit ($RULES_SIZE bytes)"
    fi
fi

# Atomic pointer cutover last so clients never see a manifest referencing un-uploaded assets.
put_object "releases/latest.json" "$MANIFEST_PATH" "public, max-age=60, must-revalidate" "application/json; charset=utf-8"

echo "Mirror publish complete (dry_run=${DRY_RUN}) for CleanNest v${VERSION} (${BUILD_NUMBER})."
