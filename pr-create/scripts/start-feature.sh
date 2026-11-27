#!/usr/bin/env bash
# 最新化した <切る元のブランチ>（preflight.sh の START_FROM）から作業ブランチを切る。未コミット変更は stash で持ち越す。
# 使い方（対象リポジトリのルートで）: start-feature.sh <切る元のブランチ> <作業ブランチ名>
# 途中で失敗したら、merge/rebase/コンフリクト解決などの回復操作はせずに止まる。
set -uo pipefail
main=${1:?切る元のブランチを指定する}
branch=${2:?作業ブランチ名を指定する}
stashed=no
fail() { echo "START_FAIL=$1"; echo "STASHED=$stashed"; echo "MESSAGE=$2"; exit 1; }

# stash は worktree 間で共有されるので、pop（先頭を戻す）ではなく自分の entry を SHA で特定して戻す
if [ -n "$(git status --porcelain)" ]; then
  git stash push -u -m "pr-create: carry to $branch" >/dev/null || fail stash "stash に失敗した"
  stash_sha=$(git rev-parse 'stash@{0}')
  stashed="yes($stash_sha)"
fi

git checkout -q "$main" || fail checkout "$main に切り替えられない"
git pull -q --ff-only || fail pull "pull --ff-only に失敗した（ローカル $main が進んでいる等）。merge/rebase はしない"
git checkout -q -b "$branch" || fail branch "$branch を作れない（同名ブランチがある等）"

# upstream が共有ブランチを指したままだと、git push 単独で未レビューの変更が共有ブランチに乗る。必ず外す。
git branch --unset-upstream 2>/dev/null || true
git rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 && fail upstream "upstream を外せない"

if [ "$stashed" != no ]; then
  git stash apply -q "$stash_sha" || fail stash-apply "stash の復元がコンフリクトした。解決はしない"
  ref=$(git stash list --format='%gd %H' | awk -v s="$stash_sha" '$2==s {print $1}')
  [ -n "$ref" ] && git stash drop -q "$ref"
  stashed=no
fi

echo "START_OK=1"
echo "BRANCH=$branch"
echo "STASHED=$stashed"
