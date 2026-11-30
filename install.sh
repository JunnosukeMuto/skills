#!/usr/bin/env bash
# このリポジトリのスキル（SKILL.md を持つディレクトリ）を ~/.claude/skills にコピーする。
# クローン先はどこでもよい。git pull の後に再実行すると最新版に置き換わる。
# 既にインストール済みのスキルは、置き換える前に ~/.claude/skills-backup/<日時>/ へ退避する。
# local/（会社・チーム固有の設定）は、インストール済みのものがあればそれを引き継ぐ。
# スキルの実行中にインストール先で書き換わるため（pr-create は未登録のリポジトリを config.json に追記する）、
# リポジトリ側の local/ は古いことがあり、worktree には存在しない。
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
skills_dir="$HOME/.claude/skills"
backup_dir="$HOME/.claude/skills-backup/$(date +%Y%m%d-%H%M%S)"

mkdir -p "$skills_dir"

for skill_md in "$repo_dir"/*/SKILL.md; do
  [ -f "$skill_md" ] || continue
  name="$(basename "$(dirname "$skill_md")")"

  if [ -e "$skills_dir/$name" ]; then
    mkdir -p "$backup_dir"
    mv "$skills_dir/$name" "$backup_dir/$name"
  fi

  cp -R "$repo_dir/$name" "$skills_dir/$name"
  echo "installed: $name"

  if [ -d "$backup_dir/$name/local" ]; then
    rm -rf "$skills_dir/$name/local"
    cp -Rp "$backup_dir/$name/local" "$skills_dir/$name/local"
    echo "  kept local/: $name"
  fi
done

if [ -d "$backup_dir" ]; then
  echo "backup: $backup_dir"
fi
