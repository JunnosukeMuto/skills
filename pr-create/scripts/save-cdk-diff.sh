#!/usr/bin/env bash
# cdk diff を実行し、出力を ~/cdk-diffs/<repo>/ に保存する（提出を求められることがあるため残す）。
# 使い方（CDK リポジトリのルートで実行）:
#   save-cdk-diff.sh [-e <env>] <Stack名...>
#   -e を付けると -c <キー>=<env> を渡し、ファイル名にも環境名を入れる。
#   <キー> は local/config.json の、このリポジトリの cdk_env_context_key。
#   Stack名を省略すると全スタック（遅いので、対象を特定できないときだけ）。
# 保存先: ~/cdk-diffs/<repo>/<ブランチ名>[_<env>]_<Stack名を+連結>_<日時>.txt
set -uo pipefail
. "$(dirname "$0")/lib.sh"
fail() { echo "CDK_DIFF_FAIL=$1"; echo "MESSAGE=$2"; exit 1; }

env=""
if [ "${1:-}" = "-e" ]; then
  env="${2:?-e には環境名が必要}"; shift 2
  name=$(repo_name) || fail no-origin "origin からリポジトリ名を取れない"
  key=$(jq -er --arg r "$name" '.[$r].cdk_env_context_key | select(type=="string" and length>0)' "$PR_CREATE_CONFIG" 2>/dev/null) \
    || fail config "-e を使うには $PR_CREATE_CONFIG の $name に cdk_env_context_key が必要"
fi

toplevel=$(git rev-parse --show-toplevel) || fail not-git "git リポジトリの中で実行する"
repo=$(basename "$toplevel")
branch=$(git rev-parse --abbrev-ref HEAD | tr '/' '-')
stacks=$( [ $# -gt 0 ] && (IFS=+; echo "$*") || echo all )

dir="$HOME/cdk-diffs/$repo"
mkdir -p "$dir"
out="$dir/${branch}${env:+_$env}_${stacks}_$(date +%Y%m%d-%H%M).txt"

# --no-change-set: change set を作らずテンプレート差分だけ取る（速い）
cdk diff --no-change-set ${env:+-c "$key=$env"} "$@" 2>&1 | tee "$out"
status=${PIPESTATUS[0]}
echo "SAVED=$out"
exit "$status"
