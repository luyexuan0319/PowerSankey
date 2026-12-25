#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != "Darwin" ]]; then printf '%s\n' '请在 macOS 上编译。' >&2; exit 1; fi
if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
    printf '%s\n' '请先运行 xcode-select --install，安装苹果命令行工具。' >&2; exit 1
fi
sdk="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"
sdkVersion="$(/usr/bin/xcrun --sdk macosx --show-sdk-version)"
if [[ "${sdkVersion%%.*}" -lt 26 ]]; then
    printf '%s\n' '构建液态玻璃组件需要 macOS 26 或更新的 SDK；推荐 Xcode 27。' >&2; exit 1
fi
out="$PWD/dist"
mkdir -p "$out"
stage="$(mktemp -d "$out/.build.XXXXXX")"
app="$stage/PowerSankey.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/PowerSankey.icns "$app/Contents/Resources/"
for loc in Resources/*.lproj; do cp -R "$loc" "$app/Contents/Resources/"; done
cp THIRD-PARTY-NOTICES.txt "$app/Contents/Resources/"
arch="$(uname -m)"
if [[ "$(/usr/sbin/sysctl -in hw.optional.arm64 2>/dev/null || true)" == "1" ]]; then arch=arm64; fi
if [[ "${1:-}" == "--universal" ]]; then architectures=(arm64 x86_64); else architectures=("$arch"); fi
executables=()
for arch in "${architectures[@]}"; do
    obj="$stage/$arch"
    mkdir -p "$obj"
    for file in Localization Sampler PowerFlow GlassPanel StatusGlyph UpdateChecker UpdateInstaller main; do
        /usr/bin/xcrun --sdk macosx clang -arch "$arch" -isysroot "$sdk" -mmacosx-version-min=12.0 \
          -std=gnu17 -fobjc-arc -fmodules -O2 -Wall -Wextra -c "Sources/$file.m" -o "$obj/$file.o"
    done
    /usr/bin/xcrun --sdk macosx swiftc -target "$arch-apple-macosx12.0" -sdk "$sdk" -O -swift-version 5 \
       -parse-as-library -module-name PowerSankeyRibbons Sources/BalanceReadout.swift Sources/FlowStages.swift Sources/FlowGlassResponse.swift Sources/LiquidBands.swift "$obj/"*.o \
       -framework AppKit -framework SwiftUI -framework IOKit -framework CoreText -framework Carbon -framework ServiceManagement \
       -o "$obj/PowerSankey"
    executables+=("$obj/PowerSankey")
done
if [[ "${#executables[@]}" -gt 1 ]]; then
  /usr/bin/lipo -create "${executables[@]}" -output "$app/Contents/MacOS/PowerSankey"
else
  cp "${executables[0]}" "$app/Contents/MacOS/PowerSankey"
fi
/usr/bin/plutil -lint "$app/Contents/Info.plist" >/dev/null
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
if [[ -e "$out/PowerSankey.app" ]]; then
    mv "$out/PowerSankey.app" "$stage/Previous-PowerSankey.app"
fi
mv "$app" "$out/PowerSankey.app"
printf '已生成：%s\n' "$out/PowerSankey.app"
