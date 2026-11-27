#!/usr/bin/env bash
# pr-create preflight — 状態確認とガードを決定的に判定する。
set -uo pipefail
fail() { echo "PREFLIGHT_FAIL=$1"; echo "MESSAGE=$2"; exit 1; }

origin=$(git remote get-url origin 2>/dev/null) || fail no-origin "origin remote が無い"
# HTTPS 前提（gh の credential helper が効くのは HTTPS。SSH は token 認証が通らない）
case "$origin" in
  (git@*|ssh://*) fail ssh "origin が SSH。HTTPS に切り替えてから使う" ;;
esac

# autoSetupMerge=false ガード（未設定/true だと checkout -b で upstream が共有ブランチに付き、未レビュー push 事故になる）
asm=$(git config --get branch.autoSetupMerge || true)
[ "$asm" = "false" ] || fail autoSetupMerge "branch.autoSetupMerge が '${asm:-未設定}'（false 必須）。git config --global branch.autoSetupMerge false を設定してから使う"

# pr-review-toolkit ガード（ステップ5のセルフレビューで code-reviewer agent を使う。未導入だと後段で詰まるので先に弾く）
grep -q '"pr-review-toolkit@' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null \
  || fail no-reviewer "pr-review-toolkit プラグインが未導入。/plugin で pr-review-toolkit を入れ /reload-plugins してから使う（ステップ5のセルフレビューに必要）"

# default branch（<main>）解決 — symbolic-ref → remote show の順にフォールバック
main=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
[ -n "$main" ] || main=$(git remote show origin 2>/dev/null | sed -n 's/.*HEAD branch: //p')
[ -n "$main" ] || fail no-main "default branch を特定できない"

# ブランチ規則は local/config.json（gitignore 対象）が source of truth。
# 読めないときに既定値で進むと PR の base を取り違えるので、止める。
config="$(dirname "$0")/../local/config.json"
[ -f "$config" ] || fail no-config "$config が無い。local.example/ を local/ にコピーして編集してから使う"
jq -e '(.feature_prefix|type)=="string" and (.feature_prefix|length)>0
        and (.release_prefix|type)=="string"
        and (.direct_feature_prefix|type)=="string" and (.direct_feature_prefix|length)>0
        and (.direct_repos|type)=="array"' "$config" >/dev/null 2>&1 \
  || fail config "$config の形式が不正か jq が無い（必須キー: feature_prefix, release_prefix, direct_feature_prefix, direct_repos）"
feature_prefix=$(jq -r '.feature_prefix' "$config")
release_prefix=$(jq -r '.release_prefix' "$config")
direct_prefix=$(jq -r '.direct_feature_prefix' "$config")
direct_repos=$(jq -r '.direct_repos[]' "$config")

# release_prefix が空なら、全リポジトリで <main> への直接 PR
if [ -n "$release_prefix" ]; then
  repo=standard; prefix="$feature_prefix"; base="${release_prefix}<name>"; release_needed=yes
else
  repo=standard; prefix="$feature_prefix"; base="$main"; release_needed=no
fi

# direct_repos に載ったリポジトリは、Release ブランチを使わず <main> へ直接 PR
toplevel=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)")
for r in $direct_repos; do
  if printf '%s' "$origin" | grep -qiF "$r" || [ "$toplevel" = "$r" ]; then
    repo="$r"; prefix="$direct_prefix"; base="$main"; release_needed=no; break
  fi
done

[ -n "$(git status --porcelain)" ] && dirty=yes || dirty=no

cat <<EOF
PREFLIGHT_OK=1
REPO=$repo
MAIN=$main
FEATURE_PREFIX=$prefix
PR_BASE=$base
RELEASE_NEEDED=$release_needed
RELEASE_PREFIX=$release_prefix
CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
WORKTREE_DIRTY=$dirty
EOF
