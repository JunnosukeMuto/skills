# pr-create のスクリプトが共通で使う定義。source して使う。

# リポジトリごとのブランチ規則（gitignore 対象）
PR_CREATE_CONFIG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/local/config.json"

# origin の URL 末尾からリポジトリ名を取る（例: https://github.com/org/foo.git → foo）。config.json のキーになる。
repo_name() {
  local url
  url=$(git remote get-url origin 2>/dev/null) || return 1
  url=${url%.git}
  echo "${url##*/}"
}
