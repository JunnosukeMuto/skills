#!/usr/bin/env bash
# push 完了の合図を受けたあと、feature ブランチがリモートに乗ったかと、PR の base が存在するかを判定する。
# 使い方: post-push-check.sh <feature ブランチ名> <base ブランチ名> [<RELEASE_PREFIX>]
# base の作成はしない（リモートブランチを増やす操作なので、SKILL.md の手順でユーザーに伝えてから行う）。
set -uo pipefail
feature=${1:?feature ブランチ名を指定する}
base=${2:?base ブランチ名を指定する}
release_prefix=${3:-}

remote_has() { git ls-remote --exit-code --heads origin "$1" >/dev/null 2>&1; }

remote_has "$feature" && echo "PUSHED=yes" || echo "PUSHED=no"
remote_has "$base" && echo "BASE_EXISTS=yes" || echo "BASE_EXISTS=no"
# 同じ prefix の Release ブランチがほかにもあれば、base の取り違えに気づけるよう列挙する
if [ -n "$release_prefix" ]; then
  git ls-remote --heads origin "${release_prefix}*" 2>/dev/null | sed 's#.*refs/heads/#RELEASE_BRANCH=#'
fi
