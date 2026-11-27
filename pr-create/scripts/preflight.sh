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

# ブランチ規則は local/config.json（gitignore 対象）のリポジトリごとの項目が source of truth。
# 読めないときに既定値で進むと PR の base を取り違えるので、止める。
. "$(dirname "$0")/lib.sh"
config=$PR_CREATE_CONFIG
[ -f "$config" ] || fail no-config "$config が無い。local.example/ を local/ にコピーして編集してから使う"
jq -e 'type=="object"' "$config" >/dev/null 2>&1 || fail config "$config が JSON として読めないか jq が無い"
repo=$(repo_name) || fail no-origin "origin からリポジトリ名を取れない"

# 未登録のリポジトリは、推測で規則を決めずにインタビューへ回す（候補はリモートから機械的に出す）
if ! jq -e --arg r "$repo" 'has($r)' "$config" >/dev/null; then
  echo "PREFLIGHT_FAIL=needs-interview"
  echo "REPO=$repo"
  echo "MESSAGE=$repo は $config に未登録。SKILL.md の手順でユーザーにブランチ規則を確認し、repo-config.sh add で登録してから再実行する"
  "$(dirname "$0")/repo-config.sh" detect
  exit 1
fi

get() { jq -r --arg r "$repo" ".[\$r].$1 // empty" "$config"; }
flow=$(get flow)
default_branch=$(get default_branch)
develop_branch=$(get develop_branch)
feature_prefix=$(get feature_prefix)
release_prefix=$(get release_prefix)
hotfix_prefix=$(get hotfix_prefix)

# config とリモートの default branch が食い違うなら、config が古い。どちらが正しいか分からないので止める。
[ "$default_branch" = "$main" ] \
  || fail default-branch-mismatch "config の default_branch（${default_branch}）と origin の default branch（${main}）が違う。config を直してから使う"

# 種類（feature / hotfix）は呼び出し側が --hotfix で指定する。hotfix はユーザーが明言したときだけ。
kind=feature
[ "${1:-}" = "--hotfix" ] && kind=hotfix

case "$flow:$kind" in
  (github-flow:*)
    # github-flow に hotfix の区別は無い。どちらでも default branch へ直接 PR。
    kind=feature; prefix=$feature_prefix; start_from=$default_branch; base=$default_branch; release_needed=no ;;
  (git-flow:hotfix)
    [ -n "$hotfix_prefix" ] || fail config "$repo の hotfix_prefix が未設定"
    prefix=$hotfix_prefix; start_from=$default_branch; base=$default_branch; release_needed=no ;;
  (git-flow:feature)
    prefix=$feature_prefix
    if [ -n "$develop_branch" ]; then
      start_from=$develop_branch; base=$develop_branch; release_needed=no
    else
      [ -n "$release_prefix" ] || fail config "$repo は develop_branch も release_prefix も未設定"
      start_from=$default_branch; base="${release_prefix}<name>"; release_needed=yes
    fi ;;
  (*) fail config "$repo の flow（${flow:-未設定}）が不正。git-flow か github-flow" ;;
esac
[ -n "$prefix" ] || fail config "$repo の ${kind}_prefix が未設定"

[ -n "$(git status --porcelain)" ] && dirty=yes || dirty=no

cat <<EOF
PREFLIGHT_OK=1
REPO=$repo
FLOW=$flow
KIND=$kind
MAIN=$default_branch
START_FROM=$start_from
BRANCH_PREFIX=$prefix
PR_BASE=$base
RELEASE_NEEDED=$release_needed
RELEASE_PREFIX=$release_prefix
CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
WORKTREE_DIRTY=$dirty
EOF
