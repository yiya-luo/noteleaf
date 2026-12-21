#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

EXECUTABLE_NAME="Noteleaf"
APP_DISPLAY_NAME="拾笺 Noteleaf"
DEPLOYMENT_TARGET="13.0"
ARCHS="${ARCHS:-arm64 x86_64}"

BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_DISPLAY_NAME.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$APP_BUNDLE/Contents/Resources"

TEMP_BINARIES=()
for arch in $ARCHS; do
    temp_binary="$BUILD_DIR/$EXECUTABLE_NAME-$arch"
    TEMP_BINARIES+=("$temp_binary")

    echo "==> 编译 $arch"
    swiftc \
        -parse-as-library \
        -swift-version 5 \
        -O \
        -target "$arch-apple-macos$DEPLOYMENT_TARGET" \
        Sources/NoteleafApp.swift \
        -framework AppKit \
        -framework SwiftUI \
        -framework Carbon \
        -o "$temp_binary"
done

if [ "${#TEMP_BINARIES[@]}" -gt 1 ]; then
    echo "==> 合并 Universal Binary"
    lipo -create "${TEMP_BINARIES[@]}" -output "$MACOS_DIR/$EXECUTABLE_NAME"
    rm -f "${TEMP_BINARIES[@]}"
else
    mv "${TEMP_BINARIES[0]}" "$MACOS_DIR/$EXECUTABLE_NAME"
fi

cp Info.plist "$APP_BUNDLE/Contents/Info.plist"

echo "==> 本地 ad-hoc 签名"
codesign --force --sign - "$APP_BUNDLE"

echo "已生成：$PWD/$APP_BUNDLE"
