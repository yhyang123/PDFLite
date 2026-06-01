#!/bin/bash
# 构建 PDFLite.app — 保留 .app 目录，只覆盖二进制（不删 Info.plist）
set -e
cd "$(dirname "$0")"

echo "==> swift build"
swift build

APP=PDFLite.app
BIN=.build/debug/PDFLite

if [ ! -d "$APP" ]; then
    echo "==> 首次创建 $APP"
    mkdir -p "$APP/Contents/MacOS"
    cp Info.plist "$APP/Contents/Info.plist"
fi

cp "$BIN" "$APP/Contents/MacOS/PDFLite"

# 注册到 Launch Services（让系统识别 bundle 改动）
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$(pwd)/$APP" 2>/dev/null || true

echo "==> 完成：$(pwd)/$APP"
echo "命令行启动（看日志）：$(pwd)/$APP/Contents/MacOS/PDFLite"
