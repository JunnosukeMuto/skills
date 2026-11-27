#!/usr/bin/env bash
# local/config.json のリポジトリ登録を扱う。Claude の Bash ではキー入力を受けられないので、
# 「detect で候補を出す → Claude がユーザーに確認する → add で検証して書き込む」の 3 段で登録する。
#
# 使い方（対象リポジトリのルートで）:
#   repo-config.sh detect
#     リモートから、default branch・develop ブランチの有無・既存ブランチの prefix と件数を出す。
#   repo-config.sh add --flow <git-flow|github-flow> --default-branch <名前> --feature-prefix <prefix>
#                      [--develop-branch <名前>] [--release-prefix <prefix>] [--hotfix-prefix <prefix>]
#     現在のリポジトリを登録する。既に登録済みなら上書きせず止まる（変更は config.json を直接編集する）。
set -uo pipefail
. "$(dirname "$0")/lib.sh"
fail() { echo "REPO_CONFIG_FAIL=$1"; echo "MESSAGE=$2"; exit 1; }

detect() {
  local main
  main=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
  [ -n "$main" ] || main=$(git remote show origin 2>/dev/null | sed -n 's/.*HEAD branch: //p')
  echo "DETECTED_DEFAULT_BRANCH=${main:-不明}"

  local heads
  heads=$(git ls-remote --heads origin 2>/dev/null | sed 's#.*refs/heads/##') || fail ls-remote "git ls-remote に失敗した"
  for b in develop development dev; do
    printf '%s\n' "$heads" | grep -qxF "$b" && echo "DETECTED_DEVELOP_BRANCH=$b"
  done
  # 「xxx/」の形の prefix を件数の多い順に（feature/ 120 件 など）。候補であって、決めるのはユーザー。
  printf '%s\n' "$heads" | grep '/' | sed 's#/.*#/#' | sort | uniq -c | sort -rn | head -10 \
    | awk '{print "DETECTED_PREFIX=" $2 " (" $1 "件)"}'
}

add() {
  local flow="" default_branch="" develop_branch="" feature_prefix="" release_prefix="" hotfix_prefix="" key=""
  while [ $# -gt 0 ]; do
    case "$1" in
      (--flow) flow=${2:-} ;;
      (--default-branch) default_branch=${2:-} ;;
      (--develop-branch) develop_branch=${2:-} ;;
      (--feature-prefix) feature_prefix=${2:-} ;;
      (--release-prefix) release_prefix=${2:-} ;;
      (--hotfix-prefix) hotfix_prefix=${2:-} ;;
      (*) fail usage "不明な引数: $1" ;;
    esac
    shift 2 || fail usage "$1 に値が無い"
  done

  local repo
  repo=$(repo_name) || fail no-origin "origin からリポジトリ名を取れない"
  [ -f "$PR_CREATE_CONFIG" ] || fail no-config "$PR_CREATE_CONFIG が無い。local.example/ を local/ にコピーしてから使う"
  jq -e --arg r "$repo" 'has($r) | not' "$PR_CREATE_CONFIG" >/dev/null 2>&1 \
    || fail exists "$repo は登録済み（または config.json が読めない）。変更は config.json を直接編集する"

  [ -n "$default_branch" ] || fail usage "--default-branch は必須"
  [ -n "$feature_prefix" ] || fail usage "--feature-prefix は必須"
  git ls-remote --exit-code --heads origin "$default_branch" >/dev/null 2>&1 \
    || fail no-branch "origin に $default_branch が無い"
  case "$flow" in
    (github-flow)
      [ -z "$develop_branch$release_prefix$hotfix_prefix" ] \
        || fail usage "github-flow では --develop-branch / --release-prefix / --hotfix-prefix を指定しない" ;;
    (git-flow)
      [ -n "$hotfix_prefix" ] || fail usage "git-flow では --hotfix-prefix は必須"
      [ -n "$develop_branch$release_prefix" ] \
        || fail usage "git-flow では --develop-branch か --release-prefix のどちらかが必須（feature の PR 先になる）"
      if [ -n "$develop_branch" ]; then
        git ls-remote --exit-code --heads origin "$develop_branch" >/dev/null 2>&1 \
          || fail no-branch "origin に $develop_branch が無い"
      fi ;;
    (*) fail usage "--flow は git-flow か github-flow" ;;
  esac

  # 空文字は null として保存する（develop_branch: null のように「無い」を明示する）
  local tmp
  tmp=$(mktemp "${PR_CREATE_CONFIG}.XXXXXX") || fail write "一時ファイルを作れない"
  jq --arg r "$repo" --arg flow "$flow" --arg db "$default_branch" --arg dev "$develop_branch" \
     --arg fp "$feature_prefix" --arg rp "$release_prefix" --arg hp "$hotfix_prefix" \
     'def n: if . == "" then null else . end;
      .[$r] = {flow: $flow, default_branch: $db, develop_branch: ($dev|n),
               feature_prefix: $fp, release_prefix: ($rp|n), hotfix_prefix: ($hp|n)}' \
     "$PR_CREATE_CONFIG" >"$tmp" && mv "$tmp" "$PR_CREATE_CONFIG" \
    || { rm -f "$tmp"; fail write "$PR_CREATE_CONFIG に書き込めない"; }
  echo "REPO_CONFIG_OK=1"
  jq --arg r "$repo" '{($r): .[$r]}' "$PR_CREATE_CONFIG"
}

case "${1:-}" in
  (detect) detect ;;
  (add) shift; add "$@" ;;
  (*) fail usage "サブコマンドは detect か add" ;;
esac
