#!/bin/bash
# Build a notarized, Gatekeeper-accepted .pkg installer for CleanNest.
#
# Prerequisites (all must be on THIS Mac; Apple Developer Program membership
# alone is not enough):
#   1. Full Xcode selected: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
#      (CommandLineTools cannot compile the SwiftUI app target.)
#   2. "Developer ID Application: <Name> (<TEAMID>)" certificate + private key in Keychain.
#   3. "Developer ID Installer: <Name> (<TEAMID>)" certificate + private key in Keychain.
#   4. A notarytool credential profile, created once with:
#        xcrun notarytool store-credentials "CleanNestNotary" \
#          --apple-id "<apple-id>" --team-id "<TEAMID>" --password "<app-specific-password>"
#   5. CleanNest fully quit (build.sh refuses to replace a running bundle).
#
# Usage:
#   CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
#   CLEANNEST_INSTALLER_IDENTITY="Developer ID Installer: Name (TEAMID)" \
#   CLEANNEST_NOTARY_PROFILE="CleanNestNotary" \
#   scripts/build-installer.sh
#
# Optional: CLEANNEST_MAKE_DMG=1 also wraps the pkg into a signed/notarized DMG.
# Never pass credentials as command-line arguments or commit them to the repo.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

APP_IDENTITY="${CLEANNEST_CODESIGN_IDENTITY:-}"
INSTALLER_IDENTITY="${CLEANNEST_INSTALLER_IDENTITY:-}"
NOTARY_PROFILE="${CLEANNEST_NOTARY_PROFILE:-CleanNestNotary}"
MAKE_DMG="${CLEANNEST_MAKE_DMG:-0}"

APP_PATH="$PROJECT_DIR/build/CleanNest.app"
OUT_DIR="$PROJECT_DIR/build/installer"
VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
PKG_IDENTIFIER="com.zone.cleannest.pkg"
PKG_PATH="$OUT_DIR/CleanNest-$VERSION-$BUILD_NUMBER.pkg"
NOTARY_ZIP="$OUT_DIR/CleanNest-$VERSION-$BUILD_NUMBER-notarization.zip"

fail() { echo "安装包构建中止：$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

verify_metallib_header() {
    local metallib_path="$1"
    [[ -s "$metallib_path" ]] || fail "缺少编译后的 Metal 着色器库：$metallib_path"
    local header
    header="$(DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun metal-readobj --file-headers "$metallib_path")" \
        || fail "无法读取 Metal 着色器库头信息：$metallib_path"
    printf '%s\n' "$header" | grep -Eq '^[[:space:]]*PlatformMajor:[[:space:]]*14$' \
        || fail "Metal 着色器库最低部署目标不是 macOS 14.0 (PlatformMajor != 14)：$metallib_path"
}

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD_NUMBER" =~ ^[0-9]+$ ]] \
    || fail "无效的版本或构建号"

# Do not require a system-wide xcode-select change. Full Xcode can be selected
# for this build only, which also works for unattended release builds.
if ! xcodebuild -version >/dev/null 2>&1; then
    [[ -d /Applications/Xcode.app/Contents/Developer ]] \
        || fail "需要完整 Xcode，且当前 xcode-select 指向 Command Line Tools"
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

[[ -n "$APP_IDENTITY" ]] || fail "缺少 CLEANNEST_CODESIGN_IDENTITY（Developer ID Application）"
[[ -n "$INSTALLER_IDENTITY" ]] || fail "缺少 CLEANNEST_INSTALLER_IDENTITY（Developer ID Installer）"
[[ "$APP_IDENTITY" == "Developer ID Application:"* ]] || fail "App 签名身份必须是 Developer ID Application，本地自签名证书不能用于分发"
[[ "$INSTALLER_IDENTITY" == "Developer ID Installer:"* ]] || fail "安装包签名身份必须是 Developer ID Installer"

step "检查本机签名身份与工具"
security find-identity -v -p codesigning 2>/dev/null | grep -F "\"$APP_IDENTITY\"" >/dev/null \
    || fail "Keychain 中没有找到 App 签名身份：$APP_IDENTITY"
# Developer ID Installer is not a codesigning identity, so find-identity will
# not list it reliably. Check the certificate itself instead.
security find-certificate -a -c "Developer ID Installer" -Z 2>/dev/null | grep -F "SHA-1 hash" >/dev/null \
    || fail "Keychain 中没有 Developer ID Installer 证书（pkgbuild 签名需要，且必须含私钥）"
for tool in notarytool stapler; do xcrun --find "$tool" >/dev/null 2>&1 || fail "缺少 xcrun $tool"; done
for tool in pkgbuild productbuild pkgutil spctl hdiutil ditto jq; do command -v "$tool" >/dev/null 2>&1 || fail "缺少 $tool"; done
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
    || fail "notarytool 凭证 profile「${NOTARY_PROFILE}」不可用，请先运行 xcrun notarytool store-credentials"

if pgrep -fl "$APP_PATH/Contents/MacOS/CleanNest" >/dev/null 2>&1; then
    fail "CleanNest 正在运行，请先完全退出（build.sh 会拒绝替换运行中的 bundle）"
fi

mkdir -p "$OUT_DIR"
rm -f -- "$PKG_PATH" "$NOTARY_ZIP" "$OUT_DIR/CleanNest-$VERSION-$BUILD_NUMBER.dmg"

step "1/6 用 Developer ID 重新构建并签名 App"
EMBED_WIDGETS=0
APP_PROVISION_PROFILE="${CLEANNEST_APP_PROVISION_PROFILE:-}"
WIDGET_PROVISION_PROFILE="${CLEANNEST_WIDGET_PROVISION_PROFILE:-}"
if [[ -z "$APP_PROVISION_PROFILE" && -z "$WIDGET_PROVISION_PROFILE" && "${CLEANNEST_DISABLE_WIDGET_AUTODISCOVERY:-0}" != "1" ]]; then
    if [[ -x "$PROJECT_DIR/scripts/discover-widget-profiles.sh" ]]; then
        if DISCOVERED_PROFILES="$("$PROJECT_DIR/scripts/discover-widget-profiles.sh" --require-developer-id 2>/dev/null)"; then
            APP_PROVISION_PROFILE="$(printf '%s\n' "$DISCOVERED_PROFILES" | sed -n 's/^APP_PROFILE=//p' | head -n 1)"
            WIDGET_PROVISION_PROFILE="$(printf '%s\n' "$DISCOVERED_PROFILES" | sed -n 's/^WIDGET_PROFILE=//p' | head -n 1)"
            export CLEANNEST_APP_PROVISION_PROFILE="$APP_PROVISION_PROFILE"
            export CLEANNEST_WIDGET_PROVISION_PROFILE="$WIDGET_PROVISION_PROFILE"
            echo "已自动发现通过校验的 Developer ID 双端 Provisioning Profile，自动启用 CleanNestWidgets.appex Universal 2 打包。"
        fi
    fi
fi
if [[ -n "$APP_PROVISION_PROFILE" || -n "$WIDGET_PROVISION_PROFILE" ]]; then
    [[ -n "$APP_PROVISION_PROFILE" && -n "$WIDGET_PROVISION_PROFILE" ]] \
        || fail "启用 WidgetKit 扩展必须同时提供 CLEANNEST_APP_PROVISION_PROFILE 与 CLEANNEST_WIDGET_PROVISION_PROFILE"
    EMBED_WIDGETS=1
fi
if [[ "${CLEANNEST_UNIVERSAL:-1}" == "1" ]]; then
    UNIVERSAL_PRODUCTS=(CleanNest CleanNestMCP CleanNestCLI CleanNestLoginItem CleanNestScanner CleanNestThermalHelper)
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        UNIVERSAL_PRODUCTS+=(CleanNestWidgets)
    fi
    for product in "${UNIVERSAL_PRODUCTS[@]}"; do
        swift build -c release --arch arm64 --arch x86_64 --product "$product"
    done
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
    WIDGETS_PREBUILT=""
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        WIDGETS_PREBUILT="$BIN_DIR/CleanNestWidgets"
    fi
    CLEANNEST_CODESIGN_IDENTITY="$APP_IDENTITY" \
    CLEANNEST_PREBUILT_EXECUTABLE="$BIN_DIR/CleanNest" \
    CLEANNEST_PREBUILT_MCP_EXECUTABLE="$BIN_DIR/CleanNestMCP" \
    CLEANNEST_PREBUILT_CLI_EXECUTABLE="$BIN_DIR/CleanNestCLI" \
    CLEANNEST_PREBUILT_LOGIN_ITEM_EXECUTABLE="$BIN_DIR/CleanNestLoginItem" \
    CLEANNEST_PREBUILT_SCANNER_EXECUTABLE="$BIN_DIR/CleanNestScanner" \
    CLEANNEST_PREBUILT_THERMAL_HELPER_EXECUTABLE="$BIN_DIR/CleanNestThermalHelper" \
    CLEANNEST_PREBUILT_WIDGETS_EXECUTABLE="$WIDGETS_PREBUILT" \
        ./build.sh release
    UNIVERSAL_EXECUTABLES=(
        "$APP_PATH/Contents/MacOS/CleanNest"
        "$APP_PATH/Contents/MacOS/CleanNestMCP"
        "$APP_PATH/Contents/Helpers/cleannest"
        "$APP_PATH/Contents/Library/LoginItems/CleanNestLoginItem.app/Contents/MacOS/CleanNestLoginItem"
        "$APP_PATH/Contents/XPCServices/CleanNestScanner.xpc/Contents/MacOS/CleanNestScanner"
        "$APP_PATH/Contents/Helpers/CleanNestThermalHelper"
    )
    if [[ "$EMBED_WIDGETS" == "1" ]]; then
        UNIVERSAL_EXECUTABLES+=("$APP_PATH/Contents/PlugIns/CleanNestWidgets.appex/Contents/MacOS/CleanNestWidgets")
    fi
    for executable in "${UNIVERSAL_EXECUTABLES[@]}"; do
        [[ "$(lipo -archs "$executable")" == "x86_64 arm64" ]] \
            || fail "不是 Universal 2 可执行文件：$executable"
    done
else
    CLEANNEST_CODESIGN_IDENTITY="$APP_IDENTITY" ./build.sh release
fi
APP_TEST_REQUIREMENT='anchor apple generic and certificate leaf[subject.OU] = "NC33STD88A" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
verify_metallib_header "$APP_PATH/Contents/Resources/CNShaders.metallib"
codesign --verify --deep --strict --verbose=2 \
    --test-requirement "=${APP_TEST_REQUIREMENT#=}" "$APP_PATH"
source "$PROJECT_DIR/scripts/check-thermal-helper-bundle.sh"
verify_thermal_helper_bundle "$APP_PATH" || fail "温控助手签名或守护布局校验失败"

step "2/6 提交 App 到 Apple 公证并装订"
ditto -c -k --keepParent "$APP_PATH" "$NOTARY_ZIP"
xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"
# An unnotarized Developer ID app can be rejected by Gatekeeper. Assess only
# after Apple's ticket has been stapled to the final bundle.
spctl --assess --type execute --verbose=2 "$APP_PATH"

step "3/6 生成 Distribution 安装包（锁定 /Applications 且附带退旧启新脚本）"
COMPONENT_TEMPLATE="$PROJECT_DIR/scripts/installer/component.plist"
INSTALLER_SCRIPTS_SRC="$PROJECT_DIR/scripts/installer/scripts"
[[ -f "$COMPONENT_TEMPLATE" ]] || fail "缺少组件清单：$COMPONENT_TEMPLATE"
[[ -f "$INSTALLER_SCRIPTS_SRC/preinstall" && -f "$INSTALLER_SCRIPTS_SRC/postinstall" ]] \
    || fail "缺少安装包脚本：$INSTALLER_SCRIPTS_SRC/{preinstall,postinstall}"
sh -n "$INSTALLER_SCRIPTS_SRC/common.sh" || fail "common.sh 语法检查失败"
sh -n "$INSTALLER_SCRIPTS_SRC/preinstall" || fail "preinstall 语法检查失败"
sh -n "$INSTALLER_SCRIPTS_SRC/postinstall" || fail "postinstall 语法检查失败"

COMPONENT_PKG="$OUT_DIR/CleanNest-$VERSION-$BUILD_NUMBER-component.pkg"
PKG_STAGE_DIR="$(mktemp -d "$OUT_DIR/pkg-stage.XXXXXX")"
cleanup_pkg_stage() {
    rm -rf -- "${PKG_STAGE_DIR:-}" "${DMG_STAGE:-}"
}
trap cleanup_pkg_stage EXIT
COMPONENT_PLIST="$PKG_STAGE_DIR/component.plist"
python3 -I scripts/release_checks.py component "$COMPONENT_TEMPLATE" "$COMPONENT_PLIST"
PKG_ROOT="$PKG_STAGE_DIR/root"
PKG_SCRIPTS="$PKG_STAGE_DIR/scripts"
PKG_EXPAND="$PKG_STAGE_DIR/expanded"
mkdir -p "$PKG_ROOT" "$PKG_SCRIPTS"
ditto "$APP_PATH" "$PKG_ROOT/CleanNest.app"
install -m 0644 "$INSTALLER_SCRIPTS_SRC/common.sh" "$PKG_SCRIPTS/common.sh"
install -m 0755 "$INSTALLER_SCRIPTS_SRC/preinstall" "$PKG_SCRIPTS/preinstall"
install -m 0755 "$INSTALLER_SCRIPTS_SRC/postinstall" "$PKG_SCRIPTS/postinstall"

rm -f -- "$COMPONENT_PKG"
pkgbuild \
    --root "$PKG_ROOT" \
    --component-plist "$COMPONENT_PLIST" \
    --scripts "$PKG_SCRIPTS" \
    --install-location "/Applications" \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    "$COMPONENT_PKG"
productbuild \
    --package "$COMPONENT_PKG" \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    --sign "$INSTALLER_IDENTITY" \
    "$PKG_PATH"
LC_ALL=C pkgutil --check-signature "$PKG_PATH" | python3 -I scripts/release_checks.py leaf \
    || fail "安装包签名叶证书不符合预期"
pkgutil --payload-files "$PKG_PATH" >/dev/null
pkgutil --expand-full "$PKG_PATH" "$PKG_EXPAND"
python3 -I scripts/release_checks.py installer "$PKG_EXPAND" "$VERSION" "$BUILD_NUMBER" \
    || fail "安装包组件或脚本校验失败"
EXPANDED_APPS=("$PKG_EXPAND"/*.pkg/Payload/CleanNest.app)
[[ "${#EXPANDED_APPS[@]}" == "1" && -d "${EXPANDED_APPS[0]}" ]] \
    || fail "安装包 Payload 未包含唯一的 CleanNest.app"
EXPANDED_APP="${EXPANDED_APPS[0]}"
verify_metallib_header "$EXPANDED_APP/Contents/Resources/CNShaders.metallib"
codesign --verify --deep --strict --verbose=2 \
    --test-requirement "=${APP_TEST_REQUIREMENT#=}" "$EXPANDED_APP" \
    || fail "安装包 Payload 内 CleanNest.app 签名校验失败"
rm -rf -- "$PKG_STAGE_DIR"
rm -f -- "$COMPONENT_PKG"

step "4/6 公证并装订安装包"
xcrun notarytool submit "$PKG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$PKG_PATH"
xcrun stapler validate "$PKG_PATH"

step "5/6 Gatekeeper、同签名者规则包与校验值"
spctl --assess --type install --verbose=2 "$PKG_PATH"
RULE_BUNDLE="$OUT_DIR/CleanNestAgentRules.bundle"
RULE_ZIP="$OUT_DIR/CleanNestAgentRules.zip"
rm -rf -- "$RULE_BUNDLE"
rm -f -- "$RULE_ZIP"
swift run -c release CleanNestRuleBundleTool "$RULE_BUNDLE" --sign "$APP_IDENTITY"
codesign --verify --deep --strict --verbose=2 "$RULE_BUNDLE"
ditto -c -k --keepParent "$RULE_BUNDLE" "$RULE_ZIP"
rm -rf -- "$RULE_BUNDLE"
( cd "$OUT_DIR" && shasum -a 256 "$(basename "$PKG_PATH")" "CleanNestAgentRules.zip" > "SHA256SUMS" )

if [[ "$MAKE_DMG" == "1" ]]; then
    step "6/6 生成并公证 DMG 载体"
    DMG_PATH="$OUT_DIR/CleanNest-$VERSION-$BUILD_NUMBER.dmg"
    DMG_STAGE="$(mktemp -d "$OUT_DIR/dmg-stage.XXXXXX")"
    cp "$PKG_PATH" "$DMG_STAGE/"
    hdiutil create -volname "CleanNest $VERSION" -srcfolder "$DMG_STAGE" \
        -ov -format UDZO "$DMG_PATH"
    codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" "$DMG_PATH"
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG_PATH"
    ( cd "$OUT_DIR" && shasum -a 256 "$(basename "$DMG_PATH")" >> "SHA256SUMS" )
else
    step "6/6 跳过 DMG（设置 CLEANNEST_MAKE_DMG=1 可同时生成）"
fi

artifacts=("$(basename "$PKG_PATH")" CleanNestAgentRules.zip)
if [[ "$MAKE_DMG" == "1" ]]; then artifacts+=("$(basename "$DMG_PATH")"); fi
python3 -I scripts/release_checks.py sums "$OUT_DIR/SHA256SUMS" "${artifacts[@]}" >/dev/null

printf '\n完成：%s\n' "$PKG_PATH"
echo "版本：$VERSION ($BUILD_NUMBER)"
echo "分发前请人工核对：签名主体、公证装订、Gatekeeper 评估、SHA256SUMS 与 CHANGELOG。"
