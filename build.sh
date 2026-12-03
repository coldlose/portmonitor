#!/bin/bash
# PortMonitor.app 빌드 스크립트 / Build script
#
#   ./build.sh                      현재 아키텍처로 빌드 / build for this Mac
#   ./build.sh --run                빌드 후 실행 / build, then (re)launch
#   ./build.sh --universal          arm64 + x86_64 유니버설 바이너리 / universal binary
#   ./build.sh --version 1.2.0      앱 버전 지정 / set app version
#   ./build.sh --zip                build/PortMonitor-<version>.zip 생성 / create release zip
#   ./build.sh --dmg                build/PortMonitor-<version>.dmg 생성 / create drag-to-install disk image
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="PortMonitor"
BUNDLE_ID="io.github.coldlose.PortMonitor"
MIN_MACOS="13.0"
VERSION="0.1.0"
UNIVERSAL=0
RUN=0
ZIP=0
DMG=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --run) RUN=1 ;;
        --universal) UNIVERSAL=1 ;;
        --zip) ZIP=1 ;;
        --dmg) DMG=1 ;;
        --version) VERSION="$2"; shift ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done

APP="build/${APP_NAME}.app"
BIN="$APP/Contents/MacOS/${APP_NAME}"
SWIFT_FLAGS=(-O -swift-version 5)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" build/obj

if [[ $UNIVERSAL -eq 1 ]]; then
    for arch in arm64 x86_64; do
        swiftc "${SWIFT_FLAGS[@]}" -target "${arch}-apple-macos${MIN_MACOS}" Sources/*.swift -o "build/obj/${APP_NAME}-${arch}"
    done
    lipo -create "build/obj/${APP_NAME}-arm64" "build/obj/${APP_NAME}-x86_64" -output "$BIN"
else
    swiftc "${SWIFT_FLAGS[@]}" -target "$(uname -m)-apple-macos${MIN_MACOS}" Sources/*.swift -o "$BIN"
fi

# 앱 아이콘: Resources/AppIcon.png (1024×1024) → AppIcon.icns
ICON_PLIST=""
if [[ -f Resources/AppIcon.png ]]; then
    ICONSET="build/AppIcon.iconset"
    rm -rf "$ICONSET" && mkdir -p "$ICONSET" "$APP/Contents/Resources"
    for size in 16 32 128 256 512; do
        sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET"
    ICON_PLIST="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    ${ICON_PLIST}
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array><string>en</string><string>ko</string></array>
</dict>
</plist>
PLIST

# ad-hoc 서명 (Apple Developer 인증서 없이 로컬 실행용)
codesign --force --sign - "$APP" 2>/dev/null

echo "Built $APP ($(lipo -archs "$BIN"), v${VERSION})"

if [[ $ZIP -eq 1 ]]; then
    ZIP_PATH="build/${APP_NAME}-${VERSION}.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --keepParent "$APP" "$ZIP_PATH"
    echo "Zipped $ZIP_PATH"
    shasum -a 256 "$ZIP_PATH"
fi

if [[ $DMG -eq 1 ]]; then
    # 앱과 /Applications 바로가기를 담은 디스크 이미지.
    # 열면 배경의 화살표 위에 "앱 → Applications"가 놓이도록 Finder로 창을 꾸민다.
    DMG_PATH="build/${APP_NAME}-${VERSION}.dmg"
    STAGE="build/dmg"
    RW_DMG="build/${APP_NAME}-rw.dmg"
    rm -rf "$STAGE" "$DMG_PATH" "$RW_DMG"
    mkdir -p "$STAGE/.background"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    tiffutil -cathidpicheck packaging/dmg/background.png packaging/dmg/background@2x.png \
        -out "$STAGE/.background/background.tiff" 2>/dev/null

    if [[ -d "/Volumes/${APP_NAME}" ]]; then
        echo "warning: /Volumes/${APP_NAME} is already mounted; eject it first or the DMG layout may be applied incorrectly" >&2
    fi
    hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW_DMG"
    MOUNT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" | awk -F'\t' '/\/Volumes\//{print $NF}')
    VOLUME=$(basename "$MOUNT")

    # 마운트 직후에는 Finder가 아직 디스크를 모를 수 있어 잠시 기다린다
    for _ in $(seq 1 30); do
        osascript -e "tell application \"Finder\" to exists disk \"${VOLUME}\"" 2>/dev/null | grep -q true && break
        sleep 0.5
    done

    # 아이콘 위치는 scripts/make-dmg-background.swift의 화살표 위치와 맞춘다
    if ! osascript >/dev/null <<APPLESCRIPT
tell application "Finder"
    tell disk "${VOLUME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 860, 548}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "${APP_NAME}.app" of container window to {170, 185}
        set position of item "Applications" of container window to {490, 185}
        close
        open
        update without registering applications
        delay 2
        close
    end tell
end tell
APPLESCRIPT
    then
        echo "warning: Finder layout failed; the DMG will open without the arrow background" >&2
    fi

    # 볼륨 아이콘은 Finder 작업 뒤에 넣는다 (Finder가 창을 꾸미면서 지운다)
    if [[ -f "$APP/Contents/Resources/AppIcon.icns" ]]; then
        cp "$APP/Contents/Resources/AppIcon.icns" "$MOUNT/.VolumeIcon.icns"
        SetFile -a C "$MOUNT" 2>/dev/null || true
    fi

    sync
    rm -rf "$MOUNT/.fseventsd"
    hdiutil detach -quiet "$MOUNT" || hdiutil detach -quiet -force "$MOUNT"
    hdiutil convert -quiet "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
    rm -rf "$STAGE" "$RW_DMG"
    echo "Created $DMG_PATH"
    shasum -a 256 "$DMG_PATH"
fi

if [[ $RUN -eq 1 ]]; then
    pkill -x "$APP_NAME" 2>/dev/null || true
    open "$APP"
    echo "Launched"
fi
