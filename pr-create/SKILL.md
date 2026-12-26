---
name: pr-create
description: チームのブランチ運用（local/config.json で設定）に沿って、作業内容からブランチを切り・コミットを作り・PR を作成するまでを一連で進める。最新化したブランチから作業ブランチを切り、必要なコミットを全部作ってから push 待ちで停止し、push 後に PR を作る（git flow か GitHub flow か、どのブランチへ PR を出すかは、リポジトリごとに local/config.json で決める。未登録のリポジトリはユーザーに確認して登録する）。差分が無く設計書だけがある場合は、設計書からテスト設計・ディレクトリ構成設計・ファイル構成設計を順に承認してもらい、コミットごとに「テスト（RED）→ 実装（GREEN）→ 可読性レビュー」を回して実装する。ユーザーが「PR作って」「プルリク作成」「この変更をPRにして」「ブランチ切ってコミットして」「featureブランチ作ってPRまで」「この設計書を実装してPRまで」「〇〇を実装したい」など、変更を PR に仕立てたい・設計書から実装して PR にしたいときは明示的に呼ばれなくても必ずこの skill を使うこと。
---

# PR Create

変更を PR にするときの定型フロー。コミットまではすべてこちらで作る。ただし **作業ブランチの push だけはユーザー本人が行う**。push が「本当にこの内容で出すか」の確認ポイントなので、勝手に push しない。

**作業を始める前に `local/custom.md` を Read する。** チーム固有の追加指示（言語・リポジトリごとの注意・検証環境の手順など）が書かれており、この文書の本文より優先する。

この文書では、この skill を実行している会話を「本体」、本体が Agent tool で立てるエージェントを「サブエージェント」と呼ぶ。

## ファイル構成

決定的な判定はスクリプトに、特定のステップでしか使わない詳細は references/ に、チーム固有の規則は local/ に置く。references/ は該当ステップに来た時点で Read する。

local/ は gitignore 対象で、公開リポジトリには含めない。初めて使うときは `local.example/` を `local/` にコピーして編集する。local/ が無いと preflight.sh が止まる（既定値で進むと PR の base を取り違えるため）。

| ファイル | 使うステップ | 中身 |
|---|---|---|
| `scripts/preflight.sh` | 1 | 状態確認・ガード判定・リポジトリ規則の決定 |
| `scripts/repo-config.sh` | 1 | 未登録リポジトリの候補の検出（detect）と登録（add） |
| `local/custom.md` | 開始時 | チーム固有の追加指示 |
| `local/config.json` | 1・5 | リポジトリごとのブランチ規則と、`cdk diff` の環境指定キー |
| `scripts/start-feature.sh` | 2 | 切る元のブランチを最新化し、作業ブランチを切る |
| `references/implement-from-design.md` | 3（3-B） | 3つの設計の提示形式、既存慣習の調査と可読性レビューの依頼文 |
| `local/commit-message.md` | 3・9 | 許可 prefix の表とメッセージの書き方 |
| `scripts/check-commit-msg.sh` | 3・5・6・9 | コミットと PR タイトルの prefix 判定 |
| `scripts/save-cdk-diff.sh` | 5 | `cdk diff` を `~/cdk-diffs/<repo>/` に保存 |
| `references/self-review.md` | 5・9 | デプロイ検証・CI 予測・CI 失敗調査の依頼文 |
| `references/pr-body.md` | 6 | PR 本文の方針・フォーマット、図の作り方 |
| `scripts/post-push-check.sh` | 7 | push 済みか・base があるかの判定 |

スクリプトはすべて対象リポジトリのルートで実行する。結果は `KEY=VALUE` 形式で出力される。非ゼロ終了は失敗を意味するので、出力の `MESSAGE=` をそのままユーザーに伝えて止まる（勝手に回避しない）。

## 全体フロー

```
1. 状態確認    → preflight.sh
2. ブランチ    → start-feature.sh（切る元を最新化 → ブランチ作成 → upstream 解除）
3. commit      → 3-A 既存差分を revert 境界で分割 / 3-B 3つの設計を順に承認 → コミット単位で TDD + 可読性レビュー
4. 実測&テスト  → before/after を数値で実測し、テストを通す
5. セルフレビュー → デプロイ検証と CI 予測をサブエージェント2体で並列に
6. 停止&確認   → PR 本文と図も添えてまとめて提示し、push を依頼 ── ここで止まる ──
7. base 用意   → post-push-check.sh → 必要なら Release ブランチ作成
8. PR 作成     → gh pr create
9. CI 確認     → green まで見届ける。落ちたら原因調査をサブエージェントに任せ、直して再 push 依頼
```

## 1. 状態確認

作業の種類は feature が既定である。**ユーザーが「hotfix」「本番障害の修正」と明言したときだけ** `--hotfix` を付ける（推測で付けると、hotfix ではない変更が default branch へ直接出る）。

```bash
~/.claude/skills/pr-create/scripts/preflight.sh [--hotfix]
```

`PREFLIGHT_OK=1` なら出力の値を以降で使う。ブランチ規則は、`local/config.json` のこのリポジトリの項目から次のように決まる（スクリプトが source of truth）：

| flow | 種類 | 作業ブランチ名 | 切る元（`START_FROM`） | PR の base（`PR_BASE`） |
|---|---|---|---|---|
| `github-flow` | 区別なし | `<feature_prefix><name>` | `default_branch` | `default_branch` |
| `git-flow`（`develop_branch` が null） | feature | `<feature_prefix><name>` | `default_branch` | `<release_prefix><name>`（無ければステップ7で作る） |
| `git-flow`（`develop_branch` あり） | feature | `<feature_prefix><name>` | `develop_branch` | `develop_branch` |
| `git-flow` | hotfix | `<hotfix_prefix><name>` | `default_branch` | `default_branch` |

develop ブランチから release ブランチを切ってリリースする作業は、この skill では扱わない。config の `default_branch` が origin の default branch と食い違うときは、config が古い可能性があるので preflight が止まる。

### 未登録のリポジトリ（`PREFLIGHT_FAIL=needs-interview`）

推測で規則を決めず、ユーザーに確認して登録する。preflight は、`repo-config.sh detect` の結果（`DETECTED_DEFAULT_BRANCH`、`DETECTED_DEVELOP_BRANCH`、`DETECTED_PREFIX` と件数）を一緒に出す。

1. 検出結果を選択肢にして、AskUserQuestion で次を確認する。検出結果は候補であって、決めるのはユーザー。
   - flow（`git-flow` / `github-flow`）
   - `default_branch`、`develop_branch`（git-flow のみ。無ければ null）
   - `feature_prefix`、`release_prefix`（develop の無い git-flow のみ）、`hotfix_prefix`（git-flow のみ）
2. 回答で登録し、preflight をやり直す。`add` は値を検証し、矛盾があれば書き込まずに止まる。

```bash
~/.claude/skills/pr-create/scripts/repo-config.sh add --flow <flow> --default-branch <名前> --feature-prefix <prefix> \
  [--develop-branch <名前>] [--release-prefix <prefix>] [--hotfix-prefix <prefix>]
```

登録済みの項目を変えるとき、CDK リポジトリに `cdk_env_context_key` を足すときは、`local/config.json` を直接編集する。

`WORKTREE_DIRTY` でステップ3のモードを決める：

- `yes` → **3-A**。未コミット変更が今回 PR にする作業内容。
- `no` で設計書（ドキュメント / md / 会話中の仕様）が渡されている → **3-B**。設計書から実装する。
- `no` で設計書も無い → 何をコミットするのか会話の文脈から確認する（無ければユーザーに聞く）。
- `yes` かつ設計書もある → 既存差分を使うのか設計書から作り直すのかをユーザーに確認する（両方を勝手に混ぜない）。

## 2. 作業ブランチを切る

作業内容から短く分かりやすい `<name>` を推測する（英小文字 + ハイフン/アンダースコア、例: `slo-alert-tuning`）。名前はステップ6でまとめて確認を取るので、ここでは仮で進めてよい。prefix はステップ1の `BRANCH_PREFIX`。

```bash
~/.claude/skills/pr-create/scripts/start-feature.sh <START_FROM> <BRANCH_PREFIX><name>
```

- 常に最新化した `START_FROM` から始める（古い base に起因する余計な差分・コンフリクトを避けるため）。未コミット変更は stash で持ち越す。
- upstream は無条件に外す。共有ブランチ（`origin/develop` 等）を指したまま `git push` すると、未レビューのまま共有ブランチへ直接 push されるため。push は常に明示 refspec（`git push -u origin <ブランチ名>`）で行い、upstream 任せの `git push` 単独は使わない/勧めない。
- 失敗したら `MESSAGE=` と `STASHED=`（stash が残っているか）を伝えて止まる。merge/rebase/コンフリクト解決は勝手にしない。

## 3. 必要なコミットを全部作る

### コミット分割の境界（両モード共通）

コミットの境界は **「そのコミット単体でテスト・ビルドが通り、正常動作する、revert の境界」** とする。

- 各コミットの時点でチェックアウトしても、テスト・ビルドが通り、アプリが正常に動く。途中状態（呼び出し元だけ先に変える、未使用の定義だけ足す等で壊れる状態）を履歴に残さない。
- そのコミットだけを revert しても、残りが壊れずに意味の通る状態に戻る。後のコミットが前のコミットに依存するのはよいが、前を revert したら後も一緒に戻す、という関係が読み取れる順に並べる。
- この条件を満たす範囲で小さく分ける。無関係な変更を1コミットに混ぜない。1つの塊にしかならないなら1コミットでよい。

コミットメッセージは `local/commit-message.md` の規則に従う。全コミットを作り終えたら `check-commit-msg.sh <START_FROM>` を通す。

### 3-A. 既存差分を分割する

working tree の変更を、上の境界で複数コミットに分ける。分けた各コミットの時点で、変更ファイルに関わるテスト・ビルドが通ることを確認してからコミットする。

### 3-B. 設計書から実装する

設計書を起点に、まず **テスト設計 → ディレクトリ構成設計 → ファイル構成設計** の順に1つずつ承認を取る。その後、**コミット1つを「テストを書く → 実装する → 可読性を確認する」の1サイクル**で作る。コミット分割は承認を取らず、上の境界に沿ってこちらで決める。提示形式と依頼文は `references/implement-from-design.md` にある。

#### 3-B-1. 3つの設計を順に承認してもらう（── 各段階で停止 ──）

各段階で提示して承認を待ち、承認されてから次の段階に進む。実装には着手しない。承認で前の段階の内容が変わったら、後の段階は作り直す。

**承認を依頼する前に、ファイル・関数・クラスを分割しすぎていないかを見直す。** まず既存のファイル・関数・クラスの行数をそのまま増やして対応する。分割するのは、今後の再利用が明らかなときか、分割しないとテストに支障が出るときだけにする。基準とアンチパターンは `references/implement-from-design.md` の「ファイル・関数・クラスを分割する基準」にある。

1. **テスト設計**: 要件ごとのテストケースと合格条件。テストが書けない要件は理由と代替検証を書く。設計書の曖昧・矛盾・実コードとの食い違いはここで聞く。
2. **ディレクトリ構成設計**: 新設・変更するディレクトリと役割、既存の慣習に合わせた理由。慣習の調査はサブエージェント（Explore）に任せる。
3. **ファイル構成設計**: ファイルごとの責務・公開インターフェース・テストファイル・分割の理由。

#### 3-B-2. コミットごとにサイクルを回す

承認済みのファイル構成を、上の境界に沿ってコミットに分け、依存の順に1コミットずつ次を通す。**テストと実装は同一コミットに入れる**（テストだけのコミットを先に分けると履歴に RED（テストが落ちる状態）が残り bisect が壊れる。RED は working tree の中だけで完結させる）。

1. **テストを書いて RED を確認する。** 合格条件をテストにし、実行して**落ちることを確認する**。書いた時点で通ってしまうテストは何も検証していないので、書き直す。テスト不能コミットはこの手順を飛ばし、代替検証を後段で行う。
2. **実装して GREEN（テストが通る状態）にする。** 関数やクラスを追加するときも、3-B-1 の分割の基準に従う。判定は「今回のテスト」だけでなく**変更ファイルに関わるスイート**で取る（前のコミットのテストを壊していないか）。revert 境界の条件を満たすため、ビルド（CDK なら `cdk synth`）もここで通す。
3. **可読性レビューを1回かける。** 新しく立てたサブエージェントに、未コミット diff と予定コミットメッセージ**だけ**を渡す（依頼文は `references/implement-from-design.md`）。指摘は本体が判断して反映し、再依頼はしない。見送った指摘は理由とともにステップ6で報告する。
4. **コミットする。** テスト・実装・代替検証の成果物を1コミットにする。

- サイクルの途中で設計書の曖昧・矛盾・スコープ外の問題（承認済みの設計に無い変更が必要、既存コードの別バグ等）を見つけたら、**推測で埋めず停止して確認する**。承認済みの設計の変更が要る場合も同様。
- 承認済みの設計と実装の差異（ファイルの追加・責務の移動など）は控えておき、ステップ6の停止レポートに載せる。

## 4. 実測してエビデンスを作る（停止する前に）

**PR の「エビデンス」はこの skill の中で自分で計測して作る**（設計書などから引き写さない）。停止して push を依頼する前に：

- **改修前後（before/after）を数値で実測する。** 指標は改修内容に合わせて選ぶ（レイテンシ・スループット・エラー率・クエリ本数/時間・リソース使用量・再現していた不具合の消失確認など）。実際に計測し、簡潔な表にする。数値は推測・捏造しない。
- **テストを実行する。** 関連する unit/integration テストを走らせてパスを確認する。テストが無い変更ならその場で追加してから通す。省くなら理由・リスク・後で足す道を明記する。
- 計測できない/しない場合は、なぜかを PR 本文と停止レポートに明記してユーザーに相談する。空欄で通さない。

## 5. セルフレビュー（停止する前に、必須）

push を依頼する前に、次の2つをサブエージェントに任せ、**同じメッセージで並列に立てる**。依頼文は `references/self-review.md` にある。どちらも1体ずつで、入れ子にしない。`local/custom.md` にリポジトリごとの注意（実行してはいけないコマンドなど）があれば、依頼文に必ず入れる。

| 検証 | サブエージェントの種類 | 任せる理由 |
|---|---|---|
| デプロイ成功性と動作 | `pr-review-toolkit:code-reviewer` | 書いた本人には「問題ないはず」のバイアスがかかる |
| CI 予測（CI が回すチェックのローカル実行） | `general-purpose` | CI 設定とチェック出力が長く、本体のコンテキストを埋める |

**CDK リポジトリでは、サブエージェントを立てる前に本体が `cdk diff` を保存する。** 出力は提出を求められることがあるので、サブエージェントの中で流して消さない。

```bash
# 環境を指定するときは -e <env>（local/config.json の cdk_env_context_key で -c <キー>=<env> を渡し、ファイル名にも環境名が入る）
~/.claude/skills/pr-create/scripts/save-cdk-diff.sh [-e <env>] <Stack名...>
```

- 保存したファイルのパスは出力末尾の `SAVED=` に出る。環境ごとに取るなら環境ごとに実行する。サブエージェントにはこのパスを渡し、再実行させない。
- スタックは**変更に関わるものだけ**を指定する（全スタックは遅い）。変更ファイルから対象スタックが特定できないときだけ無指定で全件。
- 保存先はスクリプトが `~/cdk-diffs/<repo>/` に固定している。リポジトリ配下に置くと、誤ってコミットに混ざるため。

結果の扱い：

- **デプロイ失敗・動作破壊と判断された指摘は blocker**。直してから停止するか、直せないなら停止レポート最上段で明示してユーザーの判断を仰ぐ。軽微な指摘は「見送る」判断を理由付きで残してよい。
- **CI 予測で落ちたものは本体が直してから停止する**（サブエージェントには直させない）。直したら該当チェックだけ本体で再実行して green を確かめる。直せない/範囲外のものは停止レポートに明記する。
- 直したことでコミットが増えたら、`check-commit-msg.sh <START_FROM>` を再度通す。

## 6. 停止して push を依頼（最重要）

止まる前に、`references/pr-body.md` に沿って **PR 本文の下書きと図を作っておく**。push の確認と本文・図のレビューを1回の停止で済ませるためである。PR タイトルも決め、`check-commit-msg.sh <START_FROM> "<PR タイトル>"` を通す。

**コミットを全部作り終えたら push せずに止まり**、以下をまとめて提示する：

- PR タイトル、本文の下書き（ファイルパスと全文）、図の PNG のパス（`~/Desktop`）
- 作業ブランチ名（この名前でよいか）
- セルフレビュー結果（blocker があれば最上段に）
- CI 予測結果（走らせたチェックと green/落ち/未実行の結果）
- コミット一覧（`git log --oneline <START_FROM>..HEAD`）と、各コミットが revert 境界になっていること（各コミット時点でテスト・ビルドが通ったか）
- 3-B のとき: 承認済みの3つの設計と実装の差異、可読性レビューで見送った指摘とその理由
- CDK のとき: 保存した `cdk diff` ファイルのパス
- PR の base 予定
- push 用コマンドの提示：

> 内容を確認のうえ、`! git push -u origin <作業ブランチ名>` を実行してください。push が終わったら「pushした」と教えてください。

## 7. push を確認し、base を用意する

ユーザーから push 完了の合図が来たら、次を実行する。

```bash
~/.claude/skills/pr-create/scripts/post-push-check.sh <作業ブランチ名> <PR_BASE（<name> は実名に置換）> <RELEASE_PREFIX>
```

- `PUSHED=no` なら、まだ push されていないと伝えて待つ。
- `RELEASE_NEEDED=no` なら `PR_BASE` がそのまま base なので、PR 作成へ進む。
- `RELEASE_NEEDED=yes` で `BASE_EXISTS=yes` なら、それを base に使う。`RELEASE_BRANCH=` に別の候補もあって曖昧なときはユーザーに確認する。
- `RELEASE_NEEDED=yes` で `BASE_EXISTS=no` なら、最新の `MAIN`（default branch）から作って push する（PR の受け皿であり、作業ブランチのコミットは含まない）。新しいリモートブランチを増やすので、作成前にその旨を一言伝える：

  ```bash
  git push origin "<MAIN>:refs/heads/<RELEASE_PREFIX><name>"
  ```

既存の Release・main を書き換える操作はしない（Release は新規作成 or base 指定のみ）。

## 8. PR 作成

```bash
gh pr create \
  --base <base ブランチ> \
  --head <作業ブランチ名> \
  --title "<ステップ6で判定済みのタイトル>" \
  --body-file <ステップ6でレビュー済みの pr-body.md>
```

- 作成できたら PR の URL と、どの図をどこに貼るかをユーザーに返す。
- `gh` が失敗したら、エラーをそのまま伝え `gh auth status` の確認を促す。勝手に別手段でリモートを操作しない。

## 9. CI が通るまで見届ける（PR 作成後）

PR を作ったら終わりにせず、CI が green になるまで確認する。ローカル予測済みでも、CI 環境固有の差（依存・環境変数・別ファイルへの影響・flaky）で落ちることはある。

```bash
gh pr checks <PR番号 or URL> --watch   # チェックが確定するまで待って結果を見る
```

- 全部 pass なら CI 通過。CI ジョブが1つも無い場合は、その旨を伝えて完了とする。
- `--watch` が長時間終わらない/使えないときは `gh pr checks <PR>` を間隔を置いてポーリングする。ずっと `pending` なら CI が起動していない可能性を伝えて指示を仰ぐ。

### CI が落ちていたら原因を直す

- **原因の特定はサブエージェント（`general-purpose`）に任せる**（依頼文は `references/self-review.md`）。失敗ログは長いので本体で読まない。「再実行したら通るかも」で済ませず、flaky が濃厚で、かつコード起因でないと根拠付きで返ってきた場合に限り再実行を提案してよい。
- 修正は本体が、作業ブランチへの**追加コミット**として作る（prefix は `local/commit-message.md` の表から選ぶ）。amend / force push はしない。直したら、ローカルで該当チェックの green と `check-commit-msg.sh <START_FROM>` を確認する。そのうえでステップ6と同じく push せずに止まり、落ちた CI の要点・原因・直した内容を添えて再 push を依頼する。
- push 後、再び `gh pr checks <PR> --watch` で確認する。このループは、green になるか、ローカルで直せない状態（インフラ起因・権限・外部依存など）に至るまで回す。直せないものは、切り分け結果と対処案を添えてユーザーに引き継ぐ。
