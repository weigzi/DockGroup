#!/bin/bash
# build.sh — 构建 DockGroup 管理器并打包 DMG
# 用法: ./build.sh
# 产物: dist/DockGroup.app（管理器） + dist/DockGroup.dmg（安装镜像）
# 分组 App 不再在这里构建——安装管理器后，在界面里「＋ 新建…」即可生成。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
DIST="$ROOT/dist"
APP="$DIST/DockGroup.app"
# 双架构：arm64（Apple 芯片）+ x86_64（Intel），任一失败则只保留可用的那个
ARCHS="arm64 x86_64"

# compile <输出路径> <源码文件...>
compile() {
    local out="$1"; shift
    local slices=()
    for arch in $ARCHS; do
        local tmp="$DIST/build-$arch-$(basename "$out")"
        mkdir -p "$(dirname "$tmp")"
        if swiftc -O -target "$arch-apple-macos12.0" -o "$tmp" "$@" 2> "$tmp.log"; then
            slices+=("$tmp")
        else
            echo "    $arch 编译失败，跳过：" && tail -5 "$tmp.log" | sed 's/^/      /'
        fi
    done
    if [ ${#slices[@]} -eq 0 ]; then echo "编译失败: $out"; exit 1; fi
    if [ ${#slices[@]} -eq 1 ]; then cp "${slices[0]}" "$out"; else lipo -create "${slices[@]}" -output "$out"; fi
}

echo "==> 清理 dist"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译启动器模板（分组 App 的内核）"
compile "$APP/Contents/Resources/DockGroupLauncher" "$ROOT/Shared.swift" "$ROOT/Launcher/main.swift"

echo "==> 编译管理器"
compile "$APP/Contents/MacOS/DockGroup" "$ROOT/Shared.swift" "$ROOT/Manager/main.swift"
rm -rf "$DIST"/build-*

echo "==> 写入 Info.plist"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>DockGroup</string>
    <key>CFBundleDisplayName</key><string>DockGroup</string>
    <key>CFBundleIdentifier</key><string>com.weigang.dockgroup.manager</string>
    <key>CFBundleExecutable</key><string>DockGroup</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF

echo "==> 生成管理器图标"
"$APP/Contents/MacOS/DockGroup" --make-icon DG "$APP/Contents/Resources/AppIcon.icns"

echo "==> ad-hoc 签名"
codesign --force -s - "$APP"

echo "==> 打包 DMG"
STAGE="$DIST/stage"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
cp "$ROOT/使用说明.txt" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "DockGroup" -srcfolder "$STAGE" -format UDZO -ov -quiet "$DIST/DockGroup.dmg"
rm -rf "$STAGE"

echo "==> 完成"
du -sh "$APP" "$DIST/DockGroup.dmg" | awk '{print "   ", $1, $2}'
lipo -archs "$APP/Contents/MacOS/DockGroup" | awk '{print "    架构:", $0}'
