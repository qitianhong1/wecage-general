#!/bin/bash
# Runs on the Mac: turns mac/ and build/guest/ (kernel, initrd, system.tar.xz, system.version, packages.tsv) into out/stage/ and, with "dmg", an installer.
set -euo pipefail
cd "$(dirname "$0")/.."
app=out/stage/微信笼子.app
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" mac/Info.plist)
rm -rf out/stage
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -target arm64-apple-macos14.0 -framework AppKit -framework Virtualization -framework Vision \
  mac/main.swift mac/Machine.swift mac/API.swift mac/Input.swift mac/ReplyCore.swift mac/Assistant.swift mac/Stats.swift -o "$app/Contents/MacOS/WeChatCage"
swiftc -O scripts/icon.swift -o out/icon && out/icon out/AppIcon.iconset
iconutil -c icns out/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp mac/Info.plist "$app/Contents/Info.plist"
for f in kernel initrd system.tar.xz system.version packages.tsv; do cp "build/guest/$f" "$app/Contents/Resources/$f"; done
chmod -R u+rwX,go+rX,go-w "$app"
codesign --force --sign - --entitlements mac/entitlements.plist "$app"
codesign --verify --strict --verbose=1 "$app"
if [ "${1:-}" = dmg ]; then
  ln -s /Applications out/stage/Applications
  sed "1s/.*/微信笼子 $version/" 使用说明.txt > out/stage/使用说明.txt
  chmod 644 out/stage/使用说明.txt
  hdiutil create -quiet -ov -volname 微信笼子 -srcfolder out/stage -format ULFO "out/WeChatCage-$version-arm64.dmg"
  hdiutil verify -quiet "out/WeChatCage-$version-arm64.dmg" && ls -l out/*.dmg
fi
du -sh "$app"
echo PACKAGE_OK
