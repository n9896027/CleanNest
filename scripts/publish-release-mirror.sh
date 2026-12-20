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

usage() {
    cat <<'EOF'
Usage: scripts/publish-release-mirror.sh [options]
  --candidate-dir <dir>   verify-release-candidate output with pkg, app zip, rules zip and SHA256SUMS
  --bucket <name>         Cloudflare R2 bucket name (default: cleannest-releases)
  --manifest <path>       Path to validated latest.json (default: <installer-dir>/latest.json)
  --dry-run               Validate all signatures, checksums, and upload plan without mutating R2
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --installer-dir|--candidate-dir) INSTALLER_DIR="$2"; shift 2 ;;
        --bucket) BUCKET="$2"; shift 2 ;;
        --manifest) MANIFEST_PATH="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || exit 1
[[ "$BUCKET" =~ ^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$ ]] || exit 1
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

python3 -I scripts/release_checks.py sums "$SHASUMS_PATH" "$PKG_NAME" "$ZIP_NAME" CleanNestAgentRules.zip >/dev/null
if [[ ! -f "$MANIFEST_PATH" ]]; then
    "$PROJECT_DIR/scripts/sync-release-metadata.sh" \
        --shasums "$SHASUMS_PATH" \
        --use-mirror \
        --manifest-out "$MANIFEST_PATH"
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT
cp "$PKG_PATH" "$ZIP_PATH" "$SHASUMS_PATH" "$WORK_DIR/"
cp "$MANIFEST_PATH" "$WORK_DIR/latest.json"
cp "$RULES_PATH" "$WORK_DIR/CleanNestAgentRules.zip"
PKG_PATH="$WORK_DIR/$PKG_NAME"
ZIP_PATH="$WORK_DIR/$ZIP_NAME"
SHASUMS_PATH="$WORK_DIR/SHA256SUMS"
RULES_PATH="$WORK_DIR/CleanNestAgentRules.zip"
MANIFEST_PATH="$WORK_DIR/latest.json"

hashes="$(python3 -I scripts/release_checks.py sums "$SHASUMS_PATH" "$PKG_NAME" "$ZIP_NAME" CleanNestAgentRules.zip)"
read -r PKG_SHA ZIP_SHA RULES_SHA <<< "$hashes"
LC_ALL=C pkgutil --check-signature "$PKG_PATH" | python3 -I scripts/release_checks.py leaf \
    || fail "Unexpected Installer signer"
xcrun stapler validate "$PKG_PATH" || fail "Missing or invalid notarization staple"
spctl --assess --type install "$PKG_PATH" >/dev/null 2>&1 || fail "spctl Gatekeeper assessment failed on $PKG_PATH"

python3 -I - "$MANIFEST_PATH" "$VERSION" "$PKG_NAME" "$PKG_SHA" "$(stat -f%z "$PKG_PATH")" <<'PY'
import json
import sys
from pathlib import Path

manifest_path, version, pkg_name, pkg_sha, pkg_size = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5])
data = json.loads(Path(manifest_path).read_text(encoding="utf-8"))
repo = "https://github.com/n9896027/CleanNest"
asset_path = f"/releases/download/v{version}/{pkg_name}"
mirror_url = f"https://dl.cleannest.si{asset_path}"
github_url = f"{repo}{asset_path}"
allowed_urls = {mirror_url, github_url}
if (
    data.get("tag_name") != f"v{version}"
    or data.get("draft") is not False
    or data.get("prerelease") is not False
    or data.get("html_url") != f"{repo}/releases/tag/v{version}"
):
    raise SystemExit("Manifest release identity mismatch")
pkg_assets = [a for a in data.get("assets", []) if isinstance(a, dict) and str(a.get("name", "")).lower().endswith(".pkg")]
if len(pkg_assets) != 1:
    raise SystemExit("Expected one PKG asset")
asset = pkg_assets[0]
fallback_urls = asset.get("fallback_download_urls")
if (
    asset.get("name") != pkg_name
    or asset.get("state") != "uploaded"
    or type(asset.get("size")) is not int
    or asset["size"] != pkg_size
    or asset.get("digest") != f"sha256:{pkg_sha}"
    or asset.get("browser_download_url") != mirror_url
    or asset.get("browser_download_url") not in allowed_urls
    or not isinstance(fallback_urls, list)
    or fallback_urls != [github_url]
    or any(url not in allowed_urls for url in fallback_urls)
):
    raise SystemExit("Manifest asset identity mismatch")
print(f"Verified manifest {manifest_path}: v{version}, pkg={pkg_name}, size={pkg_size}")
PY

python3 -I scripts/release_checks.py livecheck "$MANIFEST_PATH"
python3 -I scripts/release_mirror.py "$BUCKET" "$VERSION" "$PKG_NAME" "$ZIP_NAME" \
    "$WORK_DIR" "$INSTALLER_DIR" "$DRY_RUN"

echo "Mirror publish complete (dry_run=${DRY_RUN}) for CleanNest v${VERSION} (${BUILD_NUMBER})."
