#!/bin/bash
# 生成 PDFLite.icns —— 不依赖 Xcode，用 sips + iconutil 合成
# 输入：assets/icon-1024.png（1024x1024 PNG，最大尺寸）
# 输出：assets/PDFLite.icns
set -e
# 切到项目根目录（scripts 的上一级）
cd "$(dirname "$0")/.."

SRC="assets/icon-1024.png"
ICONSET="assets/PDFLite.iconset"
OUTPUT="assets/PDFLite.icns"

if [ ! -f "$SRC" ]; then
    echo "❌ 源图标不存在：$SRC"
    echo "请放一个 1024x1024 的 PNG 到 assets/icon-1024.png"
    exit 1
fi

rm -rf "$ICONSET"
mkdir -p "$ICONSET"

# Apple 要求的 iconset 标准尺寸
sips -z 16 16     "$SRC" --out "$ICONSET/icon_16x16.png"      > /dev/null
sips -z 32 32     "$SRC" --out "$ICONSET/icon_16x16@2x.png"   > /dev/null
sips -z 32 32     "$SRC" --out "$ICONSET/icon_32x32.png"      > /dev/null
sips -z 64 64     "$SRC" --out "$ICONSET/icon_32x32@2x.png"   > /dev/null
sips -z 128 128   "$SRC" --out "$ICONSET/icon_128x128.png"    > /dev/null
sips -z 256 256   "$SRC" --out "$ICONSET/icon_128x128@2x.png" > /dev/null
sips -z 256 256   "$SRC" --out "$ICONSET/icon_256x256.png"    > /dev/null
sips -z 512 512   "$SRC" --out "$ICONSET/icon_256x256@2x.png" > /dev/null
sips -z 512 512   "$SRC" --out "$ICONSET/icon_512x512.png"    > /dev/null
cp "$SRC" "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$OUTPUT"
rm -rf "$ICONSET"
echo "✓ $OUTPUT"
