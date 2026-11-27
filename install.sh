#!/usr/bin/env bash
# このリポジトリのスキル（SKILL.md を持つディレクトリ）を ~/.claude/skills にコピーする。
# クローン先はどこでもよい。git pull の後に再実行すると最新版に置き換わる。
# 既にインストール済みのスキルは、置き換える前に ~/.claude/skills-backup/<日時>/ へ退避する。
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
done

if [ -d "$backup_dir" ]; then
  echo "backup: $backup_dir"
fi
