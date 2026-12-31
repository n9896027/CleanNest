#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIGURATION="${1:-release}"
APP_NAME="CleanNest"
MCP_NAME="CleanNestMCP"
MCP_BUNDLE_IDENTIFIER="com.zone.cleannest.mcp"
CLI_PRODUCT_NAME="CleanNestCLI"
CLI_NAME="cleannest"
LOGIN_ITEM_NAME="CleanNestLoginItem"
SCANNER_NAME="CleanNestScanner"
WIDGETS_NAME="CleanNestWidgets"
THERMAL_HELPER_NAME="CleanNestThermalHelper"
THERMAL_DAEMON_PLIST_NAME="com.zone.cleannest.thermal-helper.plist"
BUNDLE_PATH="$PROJECT_DIR/build/$APP_NAME.app"
APP_EXECUTABLE="$BUNDLE_PATH/Contents/MacOS/$APP_NAME"
MCP_EXECUTABLE="$BUNDLE_PATH/Contents/MacOS/$MCP_NAME"
# Place the `cleannest` binary in Contents/Helpers so it never collides with
# Contents/MacOS/CleanNest on macOS's default case-insensitive APFS volume.
CLI_EXECUTABLE="$BUNDLE_PATH/Contents/Helpers/$CLI_NAME"
LOGIN_ITEM_BUNDLE="$BUNDLE_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app"
LOGIN_ITEM_EXECUTABLE="$LOGIN_ITEM_BUNDLE/Contents/MacOS/$LOGIN_ITEM_NAME"
SCANNER_BUNDLE="$BUNDLE_PATH/Contents/XPCServices/$SCANNER_NAME.xpc"
SCANNER_EXECUTABLE="$SCANNER_BUNDLE/Contents/MacOS/$SCANNER_NAME"
WIDGETS_BUNDLE="$BUNDLE_PATH/Contents/PlugIns/$WIDGETS_NAME.appex"
THERMAL_HELPER_EXECUTABLE="$BUNDLE_PATH/Contents/Helpers/$THERMAL_HELPER_NAME"
THERMAL_DAEMON_PLIST="$BUNDLE_PATH/Contents/Library/LaunchDaemons/$THERMAL_DAEMON_PLIST_NAME"
STAGING_PATH="$PROJECT_DIR/build/.$APP_NAME.app.staging.$$"
STAGING_TMP_DIR=""
ICON_TOOL="$PROJECT_DIR/build/CleanNestIconGenerator"
ICONSET_PATH="$PROJECT_DIR/build/AppIcon.iconset"
ICON_PATH="$PROJECT_DIR/build/AppIcon.icns"
ENTITLEMENTS_PATH="$PROJECT_DIR/Resources/CleanNest.entitlements"
WIDGETS_ENTITLEMENTS_PATH="$PROJECT_DIR/Resources/CleanNestWidgets.entitlements"
PREFERRED_SIGNING_IDENTITY="Yuan OS Local Code Signing"
EXPECTED_WIDGET_TEAM_ID="${CLEANNEST_WIDGET_TEAM_ID:-NC33STD88A}"

running_bundle_pids() {
    ps -ww -axo pid=,command= | awk -v app_executable="$APP_EXECUTABLE" -v scanner_executable="$SCANNER_EXECUTABLE" -v helper_executable="$THERMAL_HELPER_EXECUTABLE" '
        {
            pid = $1
            sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", $0)
            if ($0 == app_executable || index($0, app_executable " ") == 1 ||
                $0 == scanner_executable || index($0, scanner_executable " ") == 1 ||
                $0 == helper_executable || index($0, helper_executable " ") == 1) {
                print pid
            }
        }
    '
}

refuse_if_bundle_is_running() {
    local running_pids
    running_pids="$(running_bundle_pids)"
    if [[ -n "$running_pids" ]]; then
        echo "拒绝构建：$BUNDLE_PATH 正在运行（PID: $(echo "$running_pids" | tr '\n' ' ' | sed 's/[[:space:]]*$//')）。" >&2
        echo "为避免破坏 macOS 权限身份与当前进程，请先完全退出 CleanNest，再重新运行 build.sh。" >&2
        exit 2
    fi
}

cleanup_staging_bundle() {
    if [[ -n "${STAGING_PATH:-}" && "$STAGING_PATH" == "$PROJECT_DIR/build/.$APP_NAME.app.staging."* ]]; then
        rm -rf -- "$STAGING_PATH"
    fi
    if [[ -n "${STAGING_TMP_DIR:-}" && -d "$STAGING_TMP_DIR" ]]; then
        rm -rf -- "$STAGING_TMP_DIR"
    fi
}

designated_requirement() {
    local requirement_output
    local requirement
    requirement_output="$(codesign -d -r- "$1" 2>&1)"
    requirement="$(printf '%s\n' "$requirement_output" | sed -n \
        -e 's/^# designated => /designated => /' \
        -e '/^designated => /p' \
        | head -n 1)"
    if [[ -z "$requirement" ]]; then
        echo "签名验证失败：未找到 designated requirement。" >&2
        printf '%s\n' "$requirement_output" >&2
        return 1
    fi
    printf '%s\n' "$requirement"
}

verify_automation_entitlement() {
    local entitlement_value
    entitlement_value="$(
        codesign -d --entitlements :- "$1" 2>/dev/null \
            | plutil -extract 'com\.apple\.security\.automation\.apple-events' raw -o - -
    )"
    if [[ "$entitlement_value" != "true" ]]; then
        echo "签名验证失败：缺少 Finder 自动化所需的 Apple Events entitlement。" >&2
        return 1
    fi
}

verify_mcp_signing_identifier() {
    local target="$1"
    local sign_info
    sign_info="$(codesign -dv "$target" 2>&1)"
    if ! printf '%s\n' "$sign_info" | grep -Fxq "Identifier=$MCP_BUNDLE_IDENTIFIER"; then
        echo "签名验证失败：$target 的签名 Identifier 必须精确为 $MCP_BUNDLE_IDENTIFIER。" >&2
        printf '%s\n' "$sign_info" >&2
        return 1
    fi
}

verify_provision_profile() {
    local profile_path="$1"
    local label="$2"
    local decoded_plist="$3"

    if [[ ! -f "$profile_path" ]]; then
        echo "WidgetKit 配置校验失败：$label 文件不存在：$profile_path" >&2
        return 1
    fi
    if ! security cms -D -i "$profile_path" > "$decoded_plist" 2>/dev/null; then
        echo "WidgetKit 配置校验失败：$label 无法通过 security cms -D -i 解码。" >&2
        return 1
    fi
    if ! plutil -lint "$decoded_plist" >/dev/null 2>&1; then
        echo "WidgetKit 配置校验失败：$label 解码后的 plist 无效。" >&2
        return 1
    fi
    local team_id
    team_id="$(plutil -extract 'TeamIdentifier.0' raw -o - "$decoded_plist" 2>/dev/null || true)"
    if [[ -z "$team_id" ]]; then
        echo "WidgetKit 配置校验失败：$label 缺少 TeamIdentifier。" >&2
        return 1
    fi
    if [[ -n "$EXPECTED_WIDGET_TEAM_ID" && "$team_id" != "$EXPECTED_WIDGET_TEAM_ID" ]]; then
        echo "WidgetKit 配置校验失败：$label TeamIdentifier=$team_id，与预期 $EXPECTED_WIDGET_TEAM_ID 不一致。" >&2
        return 1
    fi
}

# Never rebuild or replace an app bundle that still backs a live process. TCC
# binds grants to the code identity at this path; replacing it underneath a
# running process produces cdhash mismatches and repeated permission prompts.
refuse_if_bundle_is_running
trap cleanup_staging_bundle EXIT

cd "$PROJECT_DIR"
mkdir -p "$PROJECT_DIR/build"

if [[ -z "${DEVELOPER_DIR:-}" ]] && ! xcodebuild -version >/dev/null 2>&1; then
    if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
fi

EMBED_WIDGETS=0
APP_PROVISION_PROFILE="${CLEANNEST_APP_PROVISION_PROFILE:-}"
WIDGET_PROVISION_PROFILE="${CLEANNEST_WIDGET_PROVISION_PROFILE:-}"
if [[ -z "$APP_PROVISION_PROFILE" && -z "$WIDGET_PROVISION_PROFILE" && "${CLEANNEST_DISABLE_WIDGET_AUTODISCOVERY:-0}" != "1" ]]; then
    if [[ "${CLEANNEST_CODESIGN_IDENTITY:-}" == "Developer ID Application:"* && -x "$PROJECT_DIR/scripts/discover-widget-profiles.sh" ]]; then
        if DISCOVERED_PROFILES="$("$PROJECT_DIR/scripts/discover-widget-profiles.sh" --require-developer-id 2>/dev/null)"; then
            APP_PROVISION_PROFILE="$(printf '%s\n' "$DISCOVERED_PROFILES" | sed -n 's/^APP_PROFILE=//p' | head -n 1)"
            WIDGET_PROVISION_PROFILE="$(printf '%s\n' "$DISCOVERED_PROFILES" | sed -n 's/^WIDGET_PROFILE=//p' | head -n 1)"
            echo "    已自动发现 Developer ID 双端 Provisioning Profile，将启用 WidgetKit 扩展打包。"
        fi
    fi
fi
if [[ -n "$APP_PROVISION_PROFILE" || -n "$WIDGET_PROVISION_PROFILE" ]]; then
    if [[ -z "$APP_PROVISION_PROFILE" || -z "$WIDGET_PROVISION_PROFILE" ]]; then
        echo "AMFI 保护：必须同时提供 CLEANNEST_APP_PROVISION_PROFILE 与 CLEANNEST_WIDGET_PROVISION_PROFILE 才能嵌入 CleanNestWidgets.appex。" >&2
        exit 1
    fi
    STAGING_TMP_DIR="$(mktemp -d "$PROJECT_DIR/build/.cleannest-sign.XXXXXX")"
    APP_PROFILE_PLIST="$STAGING_TMP_DIR/app-profile.plist"
    WIDGET_PROFILE_PLIST="$STAGING_TMP_DIR/widget-profile.plist"
    verify_provision_profile "$APP_PROVISION_PROFILE" "CLEANNEST_APP_PROVISION_PROFILE" "$APP_PROFILE_PLIST"
    verify_provision_profile "$WIDGET_PROVISION_PROFILE" "CLEANNEST_WIDGET_PROVISION_PROFILE" "$WIDGET_PROFILE_PLIST"
    EMBED_WIDGETS=1
fi

echo "[1/5] 编译 CleanNest、独立扫描服务、登录项、只读 CLI、只读 MCP 与温控助手 ($CONFIGURATION)"
if [[ -n "${CLEANNEST_PREBUILT_EXECUTABLE:-}" || -n "${CLEANNEST_PREBUILT_MCP_EXECUTABLE:-}" || -n "${CLEANNEST_PREBUILT_CLI_EXECUTABLE:-}" || -n "${CLEANNEST_PREBUILT_LOGIN_ITEM_EXECUTABLE:-}" || -n "${CLEANNEST_PREBUILT_SCANNER_EXECUTABLE:-}" || -n "${CLEANNEST_PREBUILT_THERMAL_HELPER_EXECUTABLE:-}" ]]; then
    if [[ -z "${CLEANNEST_PREBUILT_EXECUTABLE:-}" || -z "${CLEANNEST_PREBUILT_MCP_EXECUTABLE:-}" || -z "${CLEANNEST_PREBUILT_CLI_EXECUTABLE:-}" || -z "${CLEANNEST_PREBUILT_LOGIN_ITEM_EXECUTABLE:-}" || -z "${CLEANNEST_PREBUILT_SCANNER_EXECUTABLE:-}" || -z "${CLEANNEST_PREBUILT_THERMAL_HELPER_EXECUTABLE:-}" ]]; then
        echo "预编译模式必须同时提供 App、独立扫描服务、登录项、CLI、MCP 与温控助手六个可执行文件。" >&2
        exit 1
    fi
    if [[ ! -x "$CLEANNEST_PREBUILT_EXECUTABLE" || ! -x "$CLEANNEST_PREBUILT_MCP_EXECUTABLE" || ! -x "$CLEANNEST_PREBUILT_CLI_EXECUTABLE" || ! -x "$CLEANNEST_PREBUILT_LOGIN_ITEM_EXECUTABLE" || ! -x "$CLEANNEST_PREBUILT_SCANNER_EXECUTABLE" || ! -x "$CLEANNEST_PREBUILT_THERMAL_HELPER_EXECUTABLE" ]]; then
        echo "预编译可执行文件不存在或不可执行。" >&2
        exit 1
    fi
    APP_SOURCE="$CLEANNEST_PREBUILT_EXECUTABLE"
    MCP_SOURCE="$CLEANNEST_PREBUILT_MCP_EXECUTABLE"
    CLI_SOURCE="$CLEANNEST_PREBUILT_CLI_EXECUTABLE"
    LOGIN_ITEM_SOURCE="$CLEANNEST_PREBUILT_LOGIN_ITEM_EXECUTABLE"
    SCANNER_SOURCE="$CLEANNEST_PREBUILT_SCANNER_EXECUTABLE"
    THERMAL_HELPER_SOURCE="$CLEANNEST_PREBUILT_THERMAL_HELPER_EXECUTABLE"
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        if [[ -z "${CLEANNEST_PREBUILT_WIDGETS_EXECUTABLE:-}" || ! -x "$CLEANNEST_PREBUILT_WIDGETS_EXECUTABLE" ]]; then
            echo "预编译模式启用 WidgetKit 时必须提供有效的 CLEANNEST_PREBUILT_WIDGETS_EXECUTABLE。" >&2
            exit 1
        fi
        WIDGETS_SOURCE="$CLEANNEST_PREBUILT_WIDGETS_EXECUTABLE"
    fi
else
    swift build -c "$CONFIGURATION" --product "$APP_NAME"
    swift build -c "$CONFIGURATION" --product "$MCP_NAME"
    swift build -c "$CONFIGURATION" --product "$CLI_PRODUCT_NAME"
    swift build -c "$CONFIGURATION" --product "$LOGIN_ITEM_NAME"
    swift build -c "$CONFIGURATION" --product "$SCANNER_NAME"
    swift build -c "$CONFIGURATION" --product "$THERMAL_HELPER_NAME"
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        swift build -c "$CONFIGURATION" --product "$WIDGETS_NAME"
    fi
    BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
    APP_SOURCE="$BIN_DIR/$APP_NAME"
    MCP_SOURCE="$BIN_DIR/$MCP_NAME"
    CLI_SOURCE="$BIN_DIR/$CLI_PRODUCT_NAME"
    LOGIN_ITEM_SOURCE="$BIN_DIR/$LOGIN_ITEM_NAME"
    SCANNER_SOURCE="$BIN_DIR/$SCANNER_NAME"
    THERMAL_HELPER_SOURCE="$BIN_DIR/$THERMAL_HELPER_NAME"
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        WIDGETS_SOURCE="$BIN_DIR/$WIDGETS_NAME"
    fi
fi

if [[ "$BUNDLE_PATH" != "$PROJECT_DIR/build/CleanNest.app" ]]; then
    echo "拒绝清理异常构建路径：$BUNDLE_PATH" >&2
    exit 1
fi

echo "[2/5] 生成 App 图标"
mkdir -p "$PROJECT_DIR/build"
swiftc -DICON_GENERATOR -framework AppKit -framework SwiftUI \
    "$PROJECT_DIR/Sources/CleanNest/BrandMark.swift" \
    "$PROJECT_DIR/Tools/IconGenerator.swift" \
    -o "$ICON_TOOL"
rm -rf -- "$ICONSET_PATH"
rm -f -- "$ICON_PATH"
"$ICON_TOOL" "$ICONSET_PATH"
iconutil -c icns "$ICONSET_PATH" -o "$ICON_PATH"

echo "[3/5] 组装 App Bundle"
rm -rf -- "$STAGING_PATH"
mkdir -p "$STAGING_PATH/Contents/MacOS" "$STAGING_PATH/Contents/Helpers" "$STAGING_PATH/Contents/Resources" \
    "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app/Contents/MacOS" \
    "$STAGING_PATH/Contents/Library/LaunchDaemons" \
    "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc/Contents/MacOS"
install -m 755 "$APP_SOURCE" "$STAGING_PATH/Contents/MacOS/$APP_NAME"
install -m 755 "$MCP_SOURCE" "$STAGING_PATH/Contents/MacOS/$MCP_NAME"
install -m 755 "$CLI_SOURCE" "$STAGING_PATH/Contents/Helpers/$CLI_NAME"
install -m 755 "$LOGIN_ITEM_SOURCE" \
    "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app/Contents/MacOS/$LOGIN_ITEM_NAME"
install -m 755 "$SCANNER_SOURCE" \
    "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc/Contents/MacOS/$SCANNER_NAME"
install -m 755 "$THERMAL_HELPER_SOURCE" \
    "$STAGING_PATH/Contents/Helpers/$THERMAL_HELPER_NAME"
install -m 644 "$PROJECT_DIR/Resources/CleanNestThermalHelper-LaunchDaemon.plist" \
    "$STAGING_PATH/Contents/Library/LaunchDaemons/$THERMAL_DAEMON_PLIST_NAME"
install -m 644 "$PROJECT_DIR/Resources/Info.plist" "$STAGING_PATH/Contents/Info.plist"
install -m 644 "$PROJECT_DIR/Resources/CleanNestLoginItem-Info.plist" \
    "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app/Contents/Info.plist"
install -m 644 "$PROJECT_DIR/Resources/CleanNestScanner-Info.plist" \
    "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc/Contents/Info.plist"
install -m 644 "$ICON_PATH" "$STAGING_PATH/Contents/Resources/AppIcon.icns"

METAL_SOURCE="$PROJECT_DIR/Sources/CleanNest/Shaders/CNShaders.metal"
if [[ ! -s "$METAL_SOURCE" ]]; then
    echo "Metal 着色器源码缺失或为空：$METAL_SOURCE" >&2
    exit 1
fi
echo "    编译 Metal 着色器 CNShaders.metal -> CNShaders.metallib (macOS 14.0+)"
METAL_DEV_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
METAL_AIR="$PROJECT_DIR/build/CNShaders.air"
METAL_LIB="$PROJECT_DIR/build/CNShaders.metallib"
rm -f -- "$METAL_AIR" "$METAL_LIB"
DEVELOPER_DIR="$METAL_DEV_DIR" xcrun -sdk macosx metal -mmacosx-version-min=14.0 -c \
    "$METAL_SOURCE" -o "$METAL_AIR"
# metallib inherits deployment target metadata from the macOS 14.0-compiled .air module.
DEVELOPER_DIR="$METAL_DEV_DIR" xcrun -sdk macosx metallib \
    "$METAL_AIR" -o "$METAL_LIB"
if [[ ! -s "$METAL_LIB" ]]; then
    echo "Metal 着色器库编译产物缺失或为空：$METAL_LIB" >&2
    exit 1
fi
install -m 644 "$METAL_LIB" "$STAGING_PATH/Contents/Resources/CNShaders.metallib"
if [[ ! -s "$STAGING_PATH/Contents/Resources/CNShaders.metallib" ]]; then
    echo "App Bundle 缺少已编译的 Metal 着色器库：Contents/Resources/CNShaders.metallib" >&2
    exit 1
fi
METAL_HEADER="$(DEVELOPER_DIR="$METAL_DEV_DIR" xcrun metal-readobj --file-headers "$STAGING_PATH/Contents/Resources/CNShaders.metallib")"
if ! printf '%s\n' "$METAL_HEADER" | grep -Eq '^[[:space:]]*PlatformMajor:[[:space:]]*14$'; then
    echo "Metal 着色器库最低部署目标校验失败（期望 PlatformMajor: 14）：" >&2
    printf '%s\n' "$METAL_HEADER" >&2
    exit 1
fi

COSMIC_PLATE_SRC="$PROJECT_DIR/Resources/CosmicPlates/cosmic_gargantua_1600p.mp4"
if [[ ! -s "$COSMIC_PLATE_SRC" ]]; then
    echo "宇宙黑洞 1600p 母片缺失或为空：$COSMIC_PLATE_SRC" >&2
    exit 1
fi
COSMIC_PLATE_BYTES="$(stat -f '%z' "$COSMIC_PLATE_SRC")"
if (( COSMIC_PLATE_BYTES > 36700160 )); then
    echo "宇宙黑洞 1600p 母片超过 35 MB 上限（实际 ${COSMIC_PLATE_BYTES} 字节）。" >&2
    exit 1
fi
mkdir -p "$STAGING_PATH/Contents/Resources/CosmicPlates"
install -m 644 "$COSMIC_PLATE_SRC" "$STAGING_PATH/Contents/Resources/CosmicPlates/cosmic_gargantua_1600p.mp4"
if [[ -f "$PROJECT_DIR/Resources/AgentSkills/cleannest-autopilot/SKILL.md" ]]; then
    mkdir -p "$STAGING_PATH/Contents/Resources/AgentSkills/cleannest-autopilot"
    install -m 644 "$PROJECT_DIR/Resources/AgentSkills/cleannest-autopilot/SKILL.md" \
        "$STAGING_PATH/Contents/Resources/AgentSkills/cleannest-autopilot/SKILL.md"
fi
echo "    已打包宇宙黑洞 1600p 10-bit HEVC 母片 (${COSMIC_PLATE_BYTES} 字节)"

STAGING_APP_ENTITLEMENTS="$ENTITLEMENTS_PATH"
STAGING_WIDGET_ENTITLEMENTS="$WIDGETS_ENTITLEMENTS_PATH"
if [[ "$EMBED_WIDGETS" == "1" ]]; then
    echo "    已检测到通过校验的双端 Provisioning Profile，组装官方 WidgetKit 扩展：$WIDGETS_NAME.appex"
    STAGING_WIDGETS_BUNDLE="$STAGING_PATH/Contents/PlugIns/$WIDGETS_NAME.appex"
    mkdir -p "$STAGING_WIDGETS_BUNDLE/Contents/MacOS"
    install -m 755 "$WIDGETS_SOURCE" "$STAGING_WIDGETS_BUNDLE/Contents/MacOS/$WIDGETS_NAME"
    install -m 644 "$PROJECT_DIR/Resources/CleanNestWidgets-Info.plist" "$STAGING_WIDGETS_BUNDLE/Contents/Info.plist"
    install -m 644 "$APP_PROVISION_PROFILE" "$STAGING_PATH/Contents/embedded.provisionprofile"
    install -m 644 "$WIDGET_PROVISION_PROFILE" "$STAGING_WIDGETS_BUNDLE/Contents/embedded.provisionprofile"

    # Stage ephemeral signing entitlements matching the verified Provisioning Profiles
    # (application-identifier, team-identifier, and shared application-groups) without
    # ever modifying tracked Resources/CleanNest.entitlements or CleanNestWidgets.entitlements.
    APP_APPLICATION_ID="$(plutil -extract 'Entitlements.com\.apple\.application-identifier' raw -o - "$APP_PROFILE_PLIST" 2>/dev/null || true)"
    APP_TEAM_ID="$(plutil -extract 'Entitlements.com\.apple\.developer\.team-identifier' raw -o - "$APP_PROFILE_PLIST" 2>/dev/null || true)"
    WIDGET_APPLICATION_ID="$(plutil -extract 'Entitlements.com\.apple\.application-identifier' raw -o - "$WIDGET_PROFILE_PLIST" 2>/dev/null || true)"
    WIDGET_TEAM_ID="$(plutil -extract 'Entitlements.com\.apple\.developer\.team-identifier' raw -o - "$WIDGET_PROFILE_PLIST" 2>/dev/null || true)"
    WIDGET_APP_GROUP="$(plutil -extract 'Entitlements.com\.apple\.security\.application-groups.0' raw -o - "$WIDGET_PROFILE_PLIST" 2>/dev/null || true)"
    APP_APP_GROUP="$(plutil -extract 'Entitlements.com\.apple\.security\.application-groups.0' raw -o - "$APP_PROFILE_PLIST" 2>/dev/null || true)"

    STAGING_APP_ENTITLEMENTS="$STAGING_TMP_DIR/CleanNest.staged.entitlements"
    STAGING_WIDGET_ENTITLEMENTS="$STAGING_TMP_DIR/CleanNestWidgets.staged.entitlements"
    cp "$ENTITLEMENTS_PATH" "$STAGING_APP_ENTITLEMENTS"
    cp "$WIDGETS_ENTITLEMENTS_PATH" "$STAGING_WIDGET_ENTITLEMENTS"

    if [[ -n "$APP_APPLICATION_ID" ]]; then
        plutil -replace 'com\.apple\.application-identifier' -string "$APP_APPLICATION_ID" "$STAGING_APP_ENTITLEMENTS"
    fi
    if [[ -n "$APP_TEAM_ID" ]]; then
        plutil -replace 'com\.apple\.developer\.team-identifier' -string "$APP_TEAM_ID" "$STAGING_APP_ENTITLEMENTS"
    fi
    if [[ -n "$WIDGET_APPLICATION_ID" ]]; then
        plutil -replace 'com\.apple\.application-identifier' -string "$WIDGET_APPLICATION_ID" "$STAGING_WIDGET_ENTITLEMENTS"
    fi
    if [[ -n "$WIDGET_TEAM_ID" ]]; then
        plutil -replace 'com\.apple\.developer\.team-identifier' -string "$WIDGET_TEAM_ID" "$STAGING_WIDGET_ENTITLEMENTS"
    fi

    if [[ -n "$WIDGET_APP_GROUP" && "$WIDGET_APP_GROUP" == "$APP_APP_GROUP" ]]; then
        plutil -replace 'com\.apple\.security\.application-groups' -json "[\"$WIDGET_APP_GROUP\"]" "$STAGING_APP_ENTITLEMENTS"
        plutil -replace 'com\.apple\.security\.application-groups' -json "[\"$WIDGET_APP_GROUP\"]" "$STAGING_WIDGET_ENTITLEMENTS"
        plutil -replace CleanNestWidgetAppGroup -string "$WIDGET_APP_GROUP" "$STAGING_PATH/Contents/Info.plist"
        plutil -replace CleanNestWidgetAppGroup -string "$WIDGET_APP_GROUP" "$STAGING_WIDGETS_BUNDLE/Contents/Info.plist"
    fi
fi

echo "[4/5] 导出英文、简体中文与繁体中文资源"
swift "$PROJECT_DIR/Tools/LocalizationExporter.swift" \
    "$PROJECT_DIR/Resources/Localizable.xcstrings" \
    "$STAGING_PATH/Contents/Resources"
swift "$PROJECT_DIR/Tools/LocalizationExporter.swift" \
    "$PROJECT_DIR/Resources/InfoPlist.xcstrings" \
    "$STAGING_PATH/Contents/Resources"

echo "[5/5] 本地签名"
if [[ "${CLEANNEST_CODESIGN_IDENTITY+x}" == "x" ]]; then
    SIGN_IDENTITY="${CLEANNEST_CODESIGN_IDENTITY:-}"
    if [[ -z "$SIGN_IDENTITY" ]]; then
        echo "CLEANNEST_CODESIGN_IDENTITY 已设置但为空，拒绝使用不明确的签名身份。" >&2
        exit 1
    fi
    SIGN_IDENTITY_DISPLAY="${SIGN_IDENTITY}（CLEANNEST_CODESIGN_IDENTITY 覆盖）"
elif security find-identity -v -p codesigning 2>/dev/null | grep -F "\"$PREFERRED_SIGNING_IDENTITY\"" >/dev/null; then
    SIGN_IDENTITY="$PREFERRED_SIGNING_IDENTITY"
    SIGN_IDENTITY_DISPLAY="${PREFERRED_SIGNING_IDENTITY}（自动选择的稳定身份）"
else
    SIGN_IDENTITY="-"
    SIGN_IDENTITY_DISPLAY="ad-hoc（未找到稳定身份）"
    echo "警告：未找到有效的“${PREFERRED_SIGNING_IDENTITY}”，将使用 ad-hoc 签名。" >&2
    echo "警告：ad-hoc 的 designated requirement 会绑定每次构建的代码哈希，macOS 授权可能在重建后失效。" >&2
fi

if [[ "$EMBED_WIDGETS" == "1" && "$SIGN_IDENTITY" == "-" ]]; then
    echo "AMFI 保护：嵌入 CleanNestWidgets.appex 与 Provisioning Profile 时禁止使用 ad-hoc 签名。" >&2
    exit 1
fi

plutil -lint "$STAGING_PATH/Contents/Info.plist"
plutil -lint "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app/Contents/Info.plist"
plutil -lint "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc/Contents/Info.plist"
plutil -lint "$STAGING_PATH/Contents/Library/LaunchDaemons/$THERMAL_DAEMON_PLIST_NAME"
plutil -lint "$STAGING_APP_ENTITLEMENTS"
daemon_program="$(plutil -extract BundleProgram raw -o - "$STAGING_PATH/Contents/Library/LaunchDaemons/$THERMAL_DAEMON_PLIST_NAME")"
if [[ "$daemon_program" != "Contents/Helpers/$THERMAL_HELPER_NAME" ]]; then
    echo "温控助手布局校验失败：BundleProgram=$daemon_program" >&2
    exit 1
fi
if [[ "$EMBED_WIDGETS" == "1" ]]; then
    plutil -lint "$STAGING_PATH/Contents/PlugIns/$WIDGETS_NAME.appex/Contents/Info.plist"
    plutil -lint "$STAGING_WIDGET_ENTITLEMENTS"
fi

sign_thermal_helper() {
    codesign --force "$@" --identifier "com.zone.cleannest.thermal-helper" --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/Helpers/$THERMAL_HELPER_NAME"
}

sign_mcp_helper() {
    codesign --force "$@" --identifier "$MCP_BUNDLE_IDENTIFIER" --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/MacOS/$MCP_NAME"
}

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    sign_thermal_helper
    codesign --force --sign "$SIGN_IDENTITY" "$STAGING_PATH/Contents/Helpers/$CLI_NAME"
    sign_mcp_helper
    codesign --force --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app"
    codesign --force --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc"
    codesign --force --entitlements "$STAGING_APP_ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$STAGING_PATH"
elif [[ "$SIGN_IDENTITY" == "$PREFERRED_SIGNING_IDENTITY" ]]; then
    # The stable self-signed local identity preserves this Mac's TCC identity,
    # but it is not a Developer ID distribution certificate. Keep Hardened
    # Runtime while explicitly avoiding Apple's network timestamp service.
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        codesign --force --options runtime --timestamp=none --entitlements "$STAGING_WIDGET_ENTITLEMENTS" --sign "$SIGN_IDENTITY" \
            "$STAGING_PATH/Contents/PlugIns/$WIDGETS_NAME.appex"
    fi
    sign_thermal_helper --options runtime --timestamp=none
    codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$STAGING_PATH/Contents/Helpers/$CLI_NAME"
    sign_mcp_helper --options runtime --timestamp=none
    codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app"
    codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc"
    codesign --force --options runtime --timestamp=none --entitlements "$STAGING_APP_ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$STAGING_PATH"
else
    # A real distribution identity must opt into Hardened Runtime and a trusted
    # timestamp before the bundle can be submitted to Apple's notarization service.
    # Always sign strictly inside-out: .appex -> CLI/MCP/LoginItem/XPC -> main .app.
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        codesign --force --options runtime --timestamp --entitlements "$STAGING_WIDGET_ENTITLEMENTS" --sign "$SIGN_IDENTITY" \
            "$STAGING_PATH/Contents/PlugIns/$WIDGETS_NAME.appex"
    fi
    sign_thermal_helper --options runtime --timestamp
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$STAGING_PATH/Contents/Helpers/$CLI_NAME"
    sign_mcp_helper --options runtime --timestamp
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc"
    codesign --force --options runtime --timestamp --entitlements "$STAGING_APP_ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$STAGING_PATH"
fi

if [[ "$EMBED_WIDGETS" == "1" ]]; then
    codesign --verify --strict --verbose=2 "$STAGING_PATH/Contents/PlugIns/$WIDGETS_NAME.appex"
fi
if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    source "$PROJECT_DIR/scripts/check-thermal-helper-bundle.sh"
    verify_thermal_helper_bundle "$STAGING_PATH"
fi
codesign --verify --strict --verbose=2 "$STAGING_PATH/Contents/Helpers/$THERMAL_HELPER_NAME"
codesign --verify --strict --verbose=2 "$STAGING_PATH/Contents/Helpers/$CLI_NAME"
codesign --verify --strict --verbose=2 "$STAGING_PATH/Contents/MacOS/$MCP_NAME"
verify_mcp_signing_identifier "$STAGING_PATH/Contents/MacOS/$MCP_NAME"
codesign --verify --strict --verbose=2 \
    "$STAGING_PATH/Contents/Library/LoginItems/$LOGIN_ITEM_NAME.app"
codesign --verify --strict --verbose=2 \
    "$STAGING_PATH/Contents/XPCServices/$SCANNER_NAME.xpc"
codesign --verify --strict --verbose=2 "$STAGING_PATH"
verify_automation_entitlement "$STAGING_PATH"
DESIGNATED_REQUIREMENT="$(designated_requirement "$STAGING_PATH")"
if [[ "$SIGN_IDENTITY" != "-" && "$DESIGNATED_REQUIREMENT" == *"cdhash"* ]]; then
    echo "签名验证失败：稳定签名身份仍生成了仅绑定 cdhash 的 designated requirement。" >&2
    exit 1
fi

# Re-check immediately before replacing the published bundle. Compilation can
# take long enough for somebody to launch the old build after the first check.
refuse_if_bundle_is_running
if [[ "$BUNDLE_PATH" != "$PROJECT_DIR/build/CleanNest.app" ]]; then
    echo "拒绝覆盖异常构建路径：$BUNDLE_PATH" >&2
    exit 1
fi
rm -rf -- "$BUNDLE_PATH"
mv "$STAGING_PATH" "$BUNDLE_PATH"
STAGING_PATH=""

codesign --verify --strict --verbose=2 "$BUNDLE_PATH"
codesign --verify --strict --verbose=2 "$THERMAL_HELPER_EXECUTABLE"
codesign --verify --strict --verbose=2 "$CLI_EXECUTABLE"
codesign --verify --strict --verbose=2 "$MCP_EXECUTABLE"
verify_mcp_signing_identifier "$MCP_EXECUTABLE"
codesign --verify --strict --verbose=2 "$LOGIN_ITEM_BUNDLE"
codesign --verify --strict --verbose=2 "$SCANNER_BUNDLE"
if [[ "$EMBED_WIDGETS" == "1" ]]; then
    codesign --verify --strict --verbose=2 "$WIDGETS_BUNDLE"
fi
verify_automation_entitlement "$BUNDLE_PATH"
FINAL_REQUIREMENT="$(designated_requirement "$BUNDLE_PATH")"
if [[ "$FINAL_REQUIREMENT" != "$DESIGNATED_REQUIREMENT" ]]; then
    echo "签名验证失败：发布后 designated requirement 发生变化。" >&2
    exit 1
fi

echo "签名身份：$SIGN_IDENTITY_DISPLAY"
echo "指定要求：$FINAL_REQUIREMENT"
if [[ "$EMBED_WIDGETS" == "1" ]]; then
    echo "小组件扩展：已嵌入 $WIDGETS_BUNDLE"
else
    echo "小组件扩展：未提供双端 Provisioning Profile，跳过 WidgetKit .appex 注入（默认零配置桌面轻卡片 HUD 可用）"
fi

echo "完成：$BUNDLE_PATH"
echo "运行：open '$BUNDLE_PATH'"
