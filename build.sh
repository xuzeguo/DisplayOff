#!/bin/bash
# 构建 DisplayOff.app（仅依赖系统自带 clang，无需 Xcode 工程）
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DisplayOff"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 用 clang 编译 Objective-C（不走 Swift 模块，规避部分 CLT 的 SwiftBridging bug）
clang -O2 -fobjc-arc \
    -o "$APP/Contents/MacOS/$APP_NAME" \
    Sources/DisplayOff/main.m \
    -framework AppKit -framework ServiceManagement

cp Info.plist "$APP/Contents/Info.plist"

# ad-hoc 签名（本机运行足够；分发需 Developer ID）
codesign --force --sign - "$APP"

echo "构建完成: $APP"