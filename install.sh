#!/bin/bash
# 构建并安装到 ~/Applications，然后启动（菜单栏常驻）
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

DEST="$HOME/Applications"
mkdir -p "$DEST"

# 若已有实例在运行，先退出（仅限本工具自身进程）
pkill -x DisplayOff 2>/dev/null || true
sleep 1

rm -rf "$DEST/DisplayOff.app"
cp -R build/DisplayOff.app "$DEST/"

open "$DEST/DisplayOff.app"
echo "已安装并启动: $DEST/DisplayOff.app"
echo "菜单栏出现月亮图标：左键息屏，右键菜单。"