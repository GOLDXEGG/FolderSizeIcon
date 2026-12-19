#!/bin/sh
# FolderSizeIcon のアンインストーラ
#   ./uninstall.sh        … 確認してから消す
#   ./uninstall.sh --yes  … 確認なしで消す
#
# 付けたサイズ表示のアイコンを全部元に戻してから、アプリ・設定・ログを消します。
set -e

APP="/Applications/FolderSizeIcon.app"
EXE="$APP/Contents/MacOS/FolderSizeIcon"
BUNDLE_ID="io.github.goldxegg.FolderSizeIcon"
LOG="$HOME/Library/Logs/FolderSizeIcon.log"

YES=0
[ "$1" = "--yes" ] && YES=1

ask() {   # ask "質問" → y なら 0
    [ "$YES" = 1 ] && return 0
    printf '%s [y/N] ' "$1"
    read -r a
    [ "$a" = "y" ] || [ "$a" = "Y" ]
}

echo "FolderSizeIcon をアンインストールします。"
echo "サイズ表示のアイコンは元のフォルダアイコンに戻します（自分で付けたアイコンは触りません）。"
ask "続けますか？" || { echo "やめました。"; exit 0; }

# 1. 終了させる（動いたままだと、戻したアイコンをすぐ付け直してしまう）
if pgrep -x FolderSizeIcon >/dev/null; then
    osascript -e 'tell application id "'"$BUNDLE_ID"'" to quit' >/dev/null 2>&1 || true
    sleep 1
    pkill -x FolderSizeIcon 2>/dev/null || true
    sleep 0.5
fi

if [ -x "$EXE" ]; then
    # 2. アイコンを元に戻す
    "$EXE" --restore-all || echo "（アイコンを戻せなかったフォルダがあります）"
    # 3. ログイン時に起動を外す（アプリ自身にしか外せないので、消す前に頼む）
    "$EXE" --login off >/dev/null 2>&1 || true
else
    echo "アプリが見つからないため、アイコンは戻せませんでした。"
    echo "残ったアイコンは、Finder でフォルダを選んで ⌘I →左上のアイコンを選んで delete キーで消せます。"
fi

# 4. アプリ本体
if [ -d "$APP" ]; then
    rm -rf "${APP:?}"
    echo "削除: $APP"
fi

# 5. 設定・許可・ログ
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 && echo "削除: 設定 ($BUNDLE_ID)" || true
tccutil reset All "$BUNDLE_ID" >/dev/null 2>&1 || true
[ -f "$LOG" ] && rm -f "$LOG" && echo "削除: $LOG"

echo "アンインストールしました。"
