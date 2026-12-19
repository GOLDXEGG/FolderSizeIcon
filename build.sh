#!/bin/sh
# FolderSizeIcon.app をビルドする（Xcode の Command Line Tools だけで OK）
#   ./build.sh            … build/FolderSizeIcon.app を作る
#   ./build.sh --install  … さらに /Applications にインストールして起動する
set -e
cd "$(dirname "$0")"
NAME=FolderSizeIcon
APP="build/$NAME.app"
ARCH="$(uname -m)"
mkdir -p build

# Xcode のライセンスに未同意でも、Command Line Tools があればそちらでビルドする
if ! xcrun --show-sdk-path >/dev/null 2>&1 && [ -d /Library/Developer/CommandLineTools ]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

# SDK がコンパイラより新しいとビルドできないので、使える SDK を新しい順に試す
if [ -z "$SDKROOT" ]; then
    echo 'import AppKit' > build/sdkcheck.swift
    if ! swiftc -typecheck build/sdkcheck.swift >/dev/null 2>&1; then
        SDKDIR="$(xcode-select -p 2>/dev/null)"
        [ -n "$DEVELOPER_DIR" ] && SDKDIR="$DEVELOPER_DIR"
        for sdk in $(ls -d "$SDKDIR"/SDKs/MacOSX[0-9]*.sdk "$SDKDIR"/Platforms/MacOSX.platform/Developer/SDKs/MacOSX[0-9]*.sdk 2>/dev/null \
                     | while read -r p; do echo "$(basename "$p") $p"; done | sort -rV | cut -d' ' -f2-); do
            if SDKROOT="$sdk" swiftc -typecheck build/sdkcheck.swift >/dev/null 2>&1; then
                export SDKROOT="$sdk"; echo "SDK: $sdk"; break
            fi
        done
    fi
    rm -f build/sdkcheck.swift
fi

echo "コンパイル中…"
swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" -o "build/$NAME" Sources/*.swift

# デスクトップ上だと Finder が属性を付けて署名に失敗することがあるので、一時フォルダで組み立てて署名する
TMP="$(mktemp -d)"
STAGE="$TMP/$NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "build/$NAME" "$STAGE/Contents/MacOS/$NAME"
cp Info.plist "$STAGE/Contents/Info.plist"

# アプリのアイコンは、アプリ自身が描く「サイズ入りフォルダ」をそのまま使う
"build/$NAME" --render "$TMP/icon.png" 1234567890 >/dev/null
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$STAGE/Contents/Resources/AppIcon.icns"

# 署名（Apple Development 証明書があればそれを使う。作り直してもフォルダの許可が外れにくい）
if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)
fi
[ -z "$SIGN_IDENTITY" ] && SIGN_IDENTITY="-"
xattr -cr "$STAGE"
codesign --force --sign "$SIGN_IDENTITY" "$STAGE"
echo "署名: $SIGN_IDENTITY"

rm -rf "$APP"
ditto "$STAGE" "$APP"
echo "OK: $APP"

if [ "$1" = "--install" ]; then
    pkill -x "$NAME" 2>/dev/null && sleep 0.5 || true
    rm -rf "/Applications/$NAME.app"   # 上書きせず作り直す（署名の食い違いで起動できなくなるのを防ぐ）
    ditto "$STAGE" "/Applications/$NAME.app"
    echo "インストール: /Applications/$NAME.app"
    open "/Applications/$NAME.app"
fi
rm -rf "$TMP"
