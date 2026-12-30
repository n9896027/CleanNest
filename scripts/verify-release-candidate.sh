#!/bin/zsh
set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
cd "$project_dir"

if [[ -z "${DEVELOPER_DIR:-}" ]] && ! xcodebuild -version >/dev/null 2>&1; then
  if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  fi
fi

require_distribution="${CLEANNEST_REQUIRE_DISTRIBUTION:-0}"
require_strict_localization="${CLEANNEST_REQUIRE_STRICT_LOCALIZATION:-$require_distribution}"
allow_dirty="${CLEANNEST_ALLOW_DIRTY:-0}"

if [[ "$require_distribution" != "0" && "$require_distribution" != "1" ]]; then
  print -u2 "CLEANNEST_REQUIRE_DISTRIBUTION must be 0 or 1"
  exit 64
fi
if [[ "$require_strict_localization" != "0" && "$require_strict_localization" != "1" ]]; then
  print -u2 "CLEANNEST_REQUIRE_STRICT_LOCALIZATION must be 0 or 1"
  exit 64
fi

source_commit="$(git rev-parse HEAD)"
git diff --check
git diff --cached --check
source_dirty="false"
tree_status="$(git status --porcelain --untracked-files=all)"
if [[ -n "$tree_status" ]]; then
  source_dirty="true"
  if [[ "$allow_dirty" != "1" ]]; then
    print -u2 "release candidate gate: source tree is dirty"
    exit 1
  fi
fi

source_dir="$project_dir"
check_source() {
  local current tree
  current="$(git -C "$source_dir" rev-parse HEAD)" || return 1
  [[ "$current" == "$source_commit" ]] || return 1
  if [[ "$require_distribution" == "1" ]]; then
    git -C "$source_dir" diff --cached --quiet "$source_commit" -- || return 1
    git -C "$source_dir" diff --quiet -- || return 1
    tree="$(git -C "$source_dir" status --porcelain --untracked-files=all)" || return 1
    [[ -z "$tree" ]] || return 1
    if [[ "$source_dir" != "$project_dir" ]]; then
      python3 -I "$source_dir/scripts/release_checks.py" snapshot "$source_dir" "$source_commit" "$project_dir" || return 1
      git --no-optional-locks -C "$source_dir" --work-tree="$project_dir" diff --quiet "$source_commit" -- || return 1
    fi
  fi
}

if [[ "$require_distribution" == "1" ]]; then
  [[ "$source_dirty" == "false" && "$require_strict_localization" == "1" ]]
  check_source
  snapshot="$(mktemp -d)"
  trap 'rm -rf -- "$snapshot"' EXIT
  project_dir="$snapshot/source"
  mkdir "$project_dir" "$snapshot/products" "$snapshot/swift"
  git archive "$source_commit" | tar -x -C "$project_dir"
  ln -s "$snapshot/products" "$project_dir/build"
  ln -s "$snapshot/swift" "$project_dir/.build"
  script_dir="$project_dir/scripts"
  cd "$project_dir"
  check_source
fi

version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
build_number="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && "$build_number" =~ '^[0-9]+$' ]] || exit 1
for plist in Resources/CleanNestLoginItem-Info.plist Resources/CleanNestScanner-Info.plist Resources/CleanNestWidgets-Info.plist Resources/CleanNestThermalHelper-Info.plist; do
  [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]
  [[ "$(plutil -extract CFBundleVersion raw "$plist")" == "$build_number" ]]
done

localization_arguments=(
  Tools/LocalizationAudit.swift
  Resources/Localizable.xcstrings
  Sources/CleanNest
)
if [[ "$require_strict_localization" == "1" ]]; then
  localization_arguments+=(--strict-source)
fi
swift "${localization_arguments[@]}"

swift test
swift run CleanNestSelfTest
if [[ "$require_distribution" == "1" ]]; then
  [[ "$source_dirty" == "false" && "$require_strict_localization" == "1" ]]
  scripts/build-installer.sh
else
  ./build.sh release
fi

verify_metallib_header() {
  local metallib_path="$1"
  [[ -s "$metallib_path" ]] || {
    print -u2 "release candidate gate: missing compiled Metal shader library CNShaders.metallib ($metallib_path)"
    exit 1
  }
  local header
  header="$(DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun metal-readobj --file-headers "$metallib_path")" || {
    print -u2 "release candidate gate: failed to inspect CNShaders.metallib headers ($metallib_path)"
    exit 1
  }
  if ! printf '%s\n' "$header" | grep -Eq '^[[:space:]]*PlatformMajor:[[:space:]]*14$'; then
    print -u2 "release candidate gate: CNShaders.metallib deployment target is not macOS 14.0 (PlatformMajor != 14): $metallib_path"
    exit 1
  fi
}

verify_mcp_signing_identifier() {
  local mcp_path="$1"
  [[ -x "$mcp_path" ]] || {
    print -u2 "release candidate gate: missing CleanNestMCP executable ($mcp_path)"
    exit 1
  }
  codesign --verify --strict --verbose=2 "$mcp_path"
  local sign_info
  sign_info="$(codesign -dv "$mcp_path" 2>&1)" || {
    print -u2 "release candidate gate: failed to inspect CleanNestMCP signature ($mcp_path)"
    exit 1
  }
  if ! printf '%s\n' "$sign_info" | grep -Fxq "Identifier=com.zone.cleannest.mcp"; then
    print -u2 "release candidate gate: CleanNestMCP signing Identifier must equal com.zone.cleannest.mcp ($mcp_path)"
    printf '%s\n' "$sign_info" >&2
    exit 1
  fi
}

app_path="$project_dir/build/CleanNest.app"
verify_metallib_header "$app_path/Contents/Resources/CNShaders.metallib"
codesign --verify --deep --strict --verbose=2 "$app_path"
codesign --verify --strict --verbose=2 "$app_path/Contents/Helpers/cleannest"
codesign --verify --strict --verbose=2 "$app_path/Contents/Helpers/CleanNestThermalHelper"
verify_mcp_signing_identifier "$app_path/Contents/MacOS/CleanNestMCP"
helper_plist="$(otool -l "$app_path/Contents/Helpers/CleanNestThermalHelper")"
[[ "$helper_plist" == *"__info_plist"* ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$app_path/Contents/Info.plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleVersion raw "$app_path/Contents/Info.plist")" == "$build_number" ]]
cli_version_json="$("$app_path/Contents/Helpers/cleannest" version --json)"
[[ "$(printf '%s' "$cli_version_json" | jq -r '.version')" == "$version" ]]
[[ "$(printf '%s' "$cli_version_json" | jq -r '.build')" == "$build_number" ]]

authority="$(codesign -dv --verbose=4 "$app_path" 2>&1 | sed -n 's/^Authority=//p' | head -n 1)"
signing_class="local-or-adhoc"
if [[ "$authority" == Developer\ ID\ Application:* ]]; then
  signing_class="developer-id"
fi

notarization="not-stapled"
if xcrun stapler validate "$app_path" >/dev/null 2>&1; then
  notarization="stapled"
fi

gate_status="source-candidate"
typeset -a blockers
blockers=()
if [[ "$signing_class" != "developer-id" ]]; then
  blockers+=("missing Developer ID Application signature")
fi
if [[ "$notarization" != "stapled" ]]; then
  blockers+=("missing Apple notarization staple")
fi
if [[ "$require_strict_localization" != "1" ]]; then
  blockers+=("strict source localization gate was not required")
fi

pkg_source=""
pkg_notarization="not-applicable"
if [[ "$require_distribution" == "1" ]]; then
  [[ "$signing_class" == "developer-id" ]]
  app_test_requirement='anchor apple generic and certificate leaf[subject.OU] = "NC33STD88A" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
  codesign --verify --deep --strict \
    --test-requirement "=${app_test_requirement#=}" "$app_path"
  [[ "$notarization" == "stapled" ]]
  source "$script_dir/check-thermal-helper-bundle.sh"
  verify_thermal_helper_bundle "$app_path"
  spctl --assess --type execute --verbose=2 "$app_path"

  for executable in \
    "$app_path/Contents/MacOS/CleanNest" \
    "$app_path/Contents/MacOS/CleanNestMCP" \
    "$app_path/Contents/Helpers/cleannest" \
    "$app_path/Contents/Library/LoginItems/CleanNestLoginItem.app/Contents/MacOS/CleanNestLoginItem" \
    "$app_path/Contents/XPCServices/CleanNestScanner.xpc/Contents/MacOS/CleanNestScanner" \
    "$app_path/Contents/PlugIns/CleanNestWidgets.appex/Contents/MacOS/CleanNestWidgets" \
    "$app_path/Contents/Helpers/CleanNestThermalHelper"; do
    [[ -x "$executable" ]] || { print -u2 "missing release component: $executable"; exit 1; }
    [[ "$(lipo -archs "$executable")" == "x86_64 arm64" ]]
  done

  pkg_source="$project_dir/build/installer/CleanNest-${version}-${build_number}.pkg"
  [[ -f "$pkg_source" ]]
  LC_ALL=C pkgutil --check-signature "$pkg_source" | python3 -I scripts/release_checks.py leaf
  python3 -I scripts/release_checks.py sums "$project_dir/build/installer/SHA256SUMS" "${pkg_source:t}" CleanNestAgentRules.zip >/dev/null
  pkgutil --expand-full "$pkg_source" "$snapshot/expanded"
  python3 -I scripts/release_checks.py installer "$snapshot/expanded" "$version" "$build_number"
  expanded_apps=("$snapshot/expanded"/*.pkg/Payload/CleanNest.app(N))
  (( ${#expanded_apps[@]} == 1 )) && [[ -d "${expanded_apps[1]}" ]] || {
    print -u2 "release candidate gate: expanded pkg payload missing CleanNest.app"
    exit 1
  }
  expanded_app="${expanded_apps[1]}"
  verify_metallib_header "$expanded_app/Contents/Resources/CNShaders.metallib"
  codesign --verify --deep --strict \
    --test-requirement "=${app_test_requirement#=}" "$expanded_app"
  verify_mcp_signing_identifier "$expanded_app/Contents/MacOS/CleanNestMCP"
  xcrun stapler validate "$pkg_source"
  pkg_notarization="stapled"
  spctl --assess --type install --verbose=2 "$pkg_source"
  gate_status="distribution-candidate"
fi

check_source
commit="$source_commit"
short_commit="${commit[1,12]}"
output_dir="${CLEANNEST_RELEASE_OUTPUT_DIR:-$source_dir/build/release-candidate/${version}-${short_commit}}"
if [[ "$output_dir" != /* ]]; then output_dir="$source_dir/$output_dir"; fi
mkdir -p "$output_dir"
output_dir="${output_dir:A}"
[[ "$output_dir" != "$project_dir"/* || "$require_distribution" == "0" ]] || exit 1
sbom_path="$output_dir/CleanNest-${version}.spdx.json"
archive_path="$output_dir/CleanNest-${version}-${build_number}.zip"
checksums_path="$output_dir/SHA256SUMS"
provenance_path="$output_dir/PROVENANCE.json"
pkg_path=""

swift Tools/SBOMGenerator.swift "$app_path" "$sbom_path"
ditto -c -k --keepParent "$app_path" "$archive_path"
rules_path=""
if [[ "$require_distribution" == "1" ]]; then
  rules_source="$project_dir/build/installer/CleanNestAgentRules.zip"
  [[ -f "$rules_source" ]]
  rules_path="$output_dir/CleanNestAgentRules.zip"
  cp -f "$rules_source" "$rules_path"
fi
if [[ -n "$pkg_source" ]]; then
  pkg_path="$output_dir/${pkg_source:t}"
  cp -f "$pkg_source" "$pkg_path"
fi
artifacts_to_hash=("${archive_path:t}" "${sbom_path:t}")
if [[ -n "$pkg_path" ]]; then
  artifacts_to_hash+=("${pkg_path:t}")
fi
if [[ -n "$rules_path" ]]; then
  artifacts_to_hash+=("${rules_path:t}")
fi
(
  cd "$output_dir"
  shasum -a 256 "${artifacts_to_hash[@]}" > "${checksums_path:t}"
)

archive_sha="$(shasum -a 256 "$archive_path" | awk '{print $1}')"
sbom_sha="$(shasum -a 256 "$sbom_path" | awk '{print $1}')"
pkg_sha=""
if [[ -n "$pkg_path" ]]; then
  pkg_sha="$(shasum -a 256 "$pkg_path" | awk '{print $1}')"
fi
rules_sha=""
if [[ -n "$rules_path" ]]; then
  rules_sha="$(shasum -a 256 "$rules_path" | awk '{print $1}')"
fi
generated_at="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
architecture="$(lipo -archs "$app_path/Contents/MacOS/CleanNest")"
swift_version="$(swift --version | head -n 1)"
blockers_json="$(printf '%s\n' "${blockers[@]:-}" | jq -R -s 'split("\n") | map(select(length > 0))')"

jq -n \
  --arg schemaVersion "3" \
  --arg sumsSHA256 "$(shasum -a 256 "$checksums_path" | awk '{print $1}')" \
  --arg product "CleanNest" \
  --arg version "$version" \
  --arg build "$build_number" \
  --arg sourceCommit "$commit" \
  --arg sourceDirty "$source_dirty" \
  --arg generatedAt "$generated_at" \
  --arg architecture "$architecture" \
  --arg swiftVersion "$swift_version" \
  --arg signingAuthority "$authority" \
  --arg signingClass "$signing_class" \
  --arg notarization "$notarization" \
  --arg pkgNotarization "$pkg_notarization" \
  --arg gateStatus "$gate_status" \
  --arg archive "${archive_path:t}" \
  --arg archiveSHA256 "$archive_sha" \
  --arg sbom "${sbom_path:t}" \
  --arg sbomSHA256 "$sbom_sha" \
  --arg pkg "${pkg_path:t}" \
  --arg pkgSHA256 "$pkg_sha" \
  --arg rules "${rules_path:t}" \
  --arg rulesSHA256 "$rules_sha" \
  --argjson blockers "$blockers_json" \
  '{
    schemaVersion: ($schemaVersion | tonumber),
    product: $product,
    version: $version,
    build: ($build | tonumber),
    source: {commit: $sourceCommit, dirty: ($sourceDirty == "true")},
    generatedAt: $generatedAt,
    buildEnvironment: {architecture: $architecture, swift: $swiftVersion},
    trust: {
      signingAuthority: $signingAuthority,
      signingClass: $signingClass,
      notarization: $notarization,
      pkgNotarization: $pkgNotarization,
      gateStatus: $gateStatus,
      blockers: $blockers
    },
    artifacts: ([
      {name: $archive, sha256: $archiveSHA256},
      {name: $sbom, sha256: $sbomSHA256}
    ] + (if $pkg == "" then [] else [{name: $pkg, sha256: $pkgSHA256}] end)
      + (if $rules == "" then [] else [{name: $rules, sha256: $rulesSHA256}] end)
      + [{name: "SHA256SUMS", sha256: $sumsSHA256}])
  }' > "$provenance_path"

jq empty "$sbom_path" "$provenance_path"
python3 -I scripts/release_checks.py provenance "$output_dir" "$commit" "$version" "$build_number" "$gate_status" "${artifacts_to_hash[@]}"
check_source
print "release_candidate=$output_dir"
print "version=$version build=$build_number commit=$commit"
print "gate_status=$gate_status signing=$signing_class notarization=$notarization pkg_notarization=$pkg_notarization"
if [[ -n "$pkg_path" ]]; then
  print "pkg=$pkg_path"
fi
if (( ${#blockers[@]} > 0 )); then
  print "distribution_blockers=${(j:; :)blockers}"
fi
