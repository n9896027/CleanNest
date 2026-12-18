# Source from build.sh, build-installer.sh, and verify-release-candidate.sh.
# Compatible with both bash and zsh.

verify_thermal_helper_layout() {
    local app="$1"
    local helper_id='com.zone.cleannest.thermal-helper'
    local daemon="$app/Contents/Library/LaunchDaemons/com.zone.cleannest.thermal-helper.plist"
    local helper="$app/Contents/Helpers/CleanNestThermalHelper"
    local helper_load_commands

    [[ -f "$daemon" && ! -L "$daemon" && -x "$helper" && ! -L "$helper" ]] || return 1
    [[ "$(stat -f '%Lp' "$daemon")" == 644 && "$(stat -f '%Lp' "$helper")" == 755 ]] || return 1
    plutil -convert json -o - "$daemon" | jq -e --arg id "$helper_id" '
        . == {
          Label: $id,
          BundleProgram: "Contents/Helpers/CleanNestThermalHelper",
          KeepAlive: { SuccessfulExit: false },
          MachServices: { ($id): true }
        }
    ' >/dev/null || return 1

    helper_load_commands="$(otool -l "$helper" 2>/dev/null)" || return 1
    [[ "$helper_load_commands" == *"__info_plist"* ]] || return 1
}

verify_thermal_helper_entitlements() {
    local binary="$1" arch="$2" is_helper="$3"
    local entitlements
    entitlements="$(codesign -d --arch "$arch" --xml --entitlements - "$binary" 2>/dev/null)" || return 1
    if [[ "$is_helper" == "1" ]]; then
        [[ -z "$entitlements" ]] || return 1
    elif [[ -n "$entitlements" ]]; then
        printf '%s' "$entitlements" | plutil -convert json -o - -- - | jq -e '
            [ .["com.apple.security.get-task-allow"],
              .["com.apple.security.cs.disable-library-validation"],
              .["com.apple.security.cs.allow-dyld-environment-variables"],
              .["com.apple.security.cs.allow-unsigned-executable-memory"],
              .["com.apple.security.cs.disable-executable-page-protection"],
              .["com.apple.security.cs.allow-jit"]
            ] | all(. == null or . == false)
        ' >/dev/null || return 1
    fi
}

verify_thermal_helper_bundle() {
    local app="$1" team='NC33STD88A'
    local app_id='com.zone.cleannest' helper_id='com.zone.cleannest.thermal-helper'
    local helper="$app/Contents/Helpers/CleanNestThermalHelper"
    local binary identifier requirement arch signature is_helper
    local thermal_arches

    verify_thermal_helper_layout "$app" || return 1

    for binary in "$app/Contents/MacOS/CleanNest" "$helper"; do
        [[ -x "$binary" && ! -L "$binary" ]] || return 1
        identifier="$app_id"
        is_helper="0"
        if [[ "$binary" == "$helper" ]]; then
            identifier="$helper_id"
            is_helper="1"
        fi
        requirement="identifier \"$identifier\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$team\""
        codesign --verify --all-architectures --strict -R="$requirement" "$binary" || return 1
        # Read each slice's public signing metadata.
        thermal_arches="$(lipo -archs "$binary")" || return 1
        [[ -n "$thermal_arches" ]] || return 1
        while IFS= read -r arch; do
            [[ -n "$arch" ]] || continue
            signature="$(codesign -d --arch "$arch" --verbose=4 "$binary" 2>&1)" || return 1
            grep -Eq '^CodeDirectory .*flags=0x[[:xdigit:]]+\([^)]*runtime[^)]*\)' <<< "$signature" || return 1
            verify_thermal_helper_entitlements "$binary" "$arch" "$is_helper" || return 1
        done < <(tr ' ' '\n' <<< "$thermal_arches")
    done
}
