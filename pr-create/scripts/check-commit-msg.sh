#!/usr/bin/env bash
# <起点>..HEAD の全コミットと PR タイトルが、許可 prefix + 半角スペース + 要約 の形かを判定する。
# 許可 prefix は local/commit-message.md（gitignore 対象）の表が source of truth（ここに一覧を重複させない）。
# 使い方: check-commit-msg.sh <起点（preflight.sh の START_FROM）> ["<PR タイトル>"]
set -uo pipefail
main=${1:?起点のブランチを指定する}
title=${2:-}
fail() { echo "CHECK_FAIL=$1"; echo "MESSAGE=$2"; exit 1; }

table="$(dirname "$0")/../local/commit-message.md"
prefixes=$(grep -oE '^\| `[A-Za-z]+:`' "$table" 2>/dev/null | grep -oE '[A-Za-z]+:')
[ -n "$prefixes" ] || fail no-prefixes "$table から許可 prefix を読めない（無ければ local.example/ を local/ にコピーして編集する）"

ng=0
check() {  # $1: 表示ラベル, $2: 判定する1行
  local p=${2%% *}
  if ! printf '%s\n' "$prefixes" | grep -qxF "$p" || [ "$2" = "$p" ]; then
    echo "NG $1: $2"; ng=1
  fi
}

commits=$(git log --format='%h %s' "$main..HEAD") || fail log "git log $main..HEAD に失敗した"
[ -n "$commits" ] || fail no-commits "$main..HEAD にコミットが無い"
while IFS= read -r line; do
  check "${line%% *}" "${line#* }"
done <<<"$commits"
[ -n "$title" ] && check "PR タイトル" "$title"

[ "$ng" = 0 ] && echo "CHECK_OK=1" || exit 1
