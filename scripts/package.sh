#!/bin/bash
# 把 PDFLite 打包成可分发的 DMG（未签名）
#
# 流程：
#   1. swift build -c release
#   2. 组装 PDFLite.app（拷贝二进制 + Info.plist + 图标）
#   3. hdiutil 制作 DMG（含 /Applications 软链，拖动安装）
#
# 产物：dist/PDFLite-<version>.dmg
#
# 注意：未签名 + 未公证。其他用户下载后首次打开需要：
#   - 右键 → 打开（绕过 Gatekeeper），或
#   - 系统设置 → 隐私与安全 → 仍要打开

set -e
cd "$(dirname "$0")/.."

VERSION="${1:-1.0}"
APP="PDFLite.app"
DIST="dist"
DMG_NAME="PDFLite-$VERSION.dmg"
DMG_PATH="$DIST/$DMG_NAME"
STAGING="$DIST/staging"

echo "==> 清理旧产物"
rm -rf "$DIST" "$APP"
mkdir -p "$DIST" "$STAGING"

# 1. Release 构建
echo "==> swift build -c release"
swift build -c release

# 2. 组装 .app
echo "==> 组装 $APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

# 更新 Info.plist 里的版本号
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"

# 拷可执行
cp .build/release/PDFLite "$APP/Contents/MacOS/PDFLite"

# 拷图标
if [ ! -f "assets/PDFLite.icns" ]; then
    echo "==> 图标缺失，先生成"
    if [ ! -f "assets/icon-1024.png" ]; then
        bash scripts/make-placeholder-icon.swift > assets/icon-1024.png 2>/dev/null || \
            ./scripts/make-placeholder-icon.swift > assets/icon-1024.png
    fi
    bash scripts/make-icon.sh
fi
cp assets/PDFLite.icns "$APP/Contents/Resources/PDFLite.icns"

# 让 Finder 重新识别 bundle
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$(pwd)/$APP" 2>/dev/null || true

# 自签 ad-hoc（移除隔离扩展属性 + 让 Gatekeeper 第一次能跑通）
# 这不是真 Developer ID 签名，只是占位让本机 / 自助分发用户少一道坎
codesign --force --deep --sign - "$APP" 2>&1 | tail -5 || true

# 3. 打 DMG
echo "==> 制作 DMG"
cp -R "$APP" "$STAGING/"
ln -sf /Applications "$STAGING/Applications"

# 写一个简短的 README 进 DMG
cat > "$STAGING/请先阅读.txt" <<'EOF'
PDFLite 安装说明
==================

把 PDFLite.app 拖到右边的 Applications 文件夹即可。

⚠️ 首次打开：
由于此版本未经 Apple 公证，macOS 默认会拦截。请：

方法 1：右键 PDFLite.app → 打开 → 在弹窗里点"打开"
方法 2：系统设置 → 隐私与安全性 → 滚到底部找 "已阻止 PDFLite" → 点"仍要打开"

打开一次之后，以后就可以正常双击启动了。
EOF

hdiutil create -volname "PDFLite $VERSION" \
    -srcfolder "$STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGING"

# 4. 报告
echo ""
echo "============================================"
echo "✓ 打包完成"
echo "  DMG：$(pwd)/$DMG_PATH"
echo "  大小：$(du -h "$DMG_PATH" | cut -f1)"
echo "  SHA256：$(shasum -a 256 "$DMG_PATH" | cut -d' ' -f1)"
echo "============================================"
echo ""
echo "本地试装："
echo "  open \"$DMG_PATH\""
