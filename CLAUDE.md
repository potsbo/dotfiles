# CLAUDE.md

## Workflow

この repo では worktree を使わず、メインの checkout を直接編集して `main` に commit する
(ユーザー全体の「worktree を切ってから編集する」方針の例外。明示的に頼まれたときだけ
branch / worktree を切る)。`~` の symlink はメインの checkout を指すので、worktree で
編集しても適用先に反映されず、試して確かめられない。

### commit 前の check

**`task check` が通るまで commit しない。** statix / deadnix / nixf-tidy / shellcheck / actionlint と、全ホストの
eval (nixpkgs の deprecation warning も error 扱い。ただし flake input の中から出る
warning は直しようがないので Taskfile の `EVAL_WARN_IGNORE` で除外する) を回す。
何を回しているかは `Taskfile.yml`。CI も同じ task を呼ぶので、手元で通れば CI も通る。
落ちたら指摘を直す。lint を黙らせるための無効化コメントは、誤検知だと説明できる
ときだけ、理由を添えて置く。

### Renovate の PR

Renovate の PR (branch `renovate/*`) には触らない: push、`gh pr update-branch`、
merge commit の追加を含む。一度でも人が触ると Renovate は "PR Edited (Blocked)"
として以後の rebase も version 更新もやめる (Dependency Dashboard #26 に並ぶ)。
CI を流し直したいときは PR 本文の rebase/retry checkbox を本人が付ける。

### Staging

**`git add -A` / `git add .` は絶対に使わない。** 明示パスか、追跡済みだけの
`git add -u` を使う。`home/.config` は丸ごと `~` に symlink されていて、gcloud の
認証情報・1Password の DB・Chrome プロファイルなど数万の実行時ファイルが
gitignore だけで除外されている。2026-07-26 に、リネームで gitignore の
path-anchor が外れたところへ `git add -A` を打って約 34,900 件を commit し、
履歴の書き換えと gc が必要になった。`git add` が数分かかったらこれが起きている。

ここのファイルを移動・リネームするときは、旧パスを全レイヤの gitignore
(root `.gitignore`, `home/.gitignore`, `home/.config/.gitignore`,
`.git/info/exclude`, `home/.config/git/ignore`) で grep すること。
ディレクトリを守る規則はそのディレクトリ自身の `.gitignore` に相対パスで置く
(root に path-anchor しない)。リネームで壊れないようにそう再構成してある (cb7311a)。

### キーバインドを変えるとき

**`docs/keymap.md` が仕様で、設定はその実装。**キーバインドに関わる設定 (xremap、niri、
Hyprland、Karabiner、Magnet、Ghostty の keybind、DMS のバインド) を変える指示を受けたら、
必ず先に `docs/keymap.md` を読んで、その変更が仕様と矛盾しないか確かめる。

- 矛盾しないなら、設定を入れてよい。ただし仕様に無い機能を足すなら、**設定より先に仕様書を
  更新する。**
- 矛盾するなら、設定を入れる前に指摘する。仕様を変えるのか、別のキーにするのかを決めてから
  手を動かす。

順序を守るのは、設定が 5 つのレイヤに散っていて、片方だけ直すと両 OS で挙動がずれるから。
過去に Option 面をウィンドウマネージャに充てて端末の編集操作を全部潰しかけた
(`docs/keymap.md` §2 に経緯がある)。仕様を先に通していれば机上で気づけた。

## Recording decisions

設計判断とそのトレードオフ、とくに「なぜこうしていないか」は、該当する設定の
直上にコメントとして残す。あとから見た人 (人でもエージェントでも) が同じ穴を
「不備だ」と再指摘して掘り返すのを止めるのが目的なので、判断がコードと一緒に
移動する場所に置くこと。

upstream の修正を待っている回避策には、外してよくなる条件と、待っている issue / PR の
URL も書く。定期メンテナンス (`.claude/skills/maintenance`) はそれを手がかりに、外せるように
なったかを確かめる。

エージェント側の私的なメモ (memory) は原則使わない。作業の進め方への指摘も、
該当する規則の直上か CLAUDE.md に書く。例外は、リポジトリに置けないものだけ:
マシン特有の状態 (鍵の失効日など) と、公開リポジトリに載せるのが不適切な内容。

書くのは why だけ。コードやパスを読めば分かること — 値がどこから来たか、他に誰が
呼んでいるか、次の行が何をするか — は書かない。

## Changing how something is managed

ここの規則は「別の目的の作業のついでに mutation を増やすな」という意味。明確に
refactoring や再構成を頼まれたときは適用しない。その場合は構造を変える案も規則を
理由に落とさず選択肢に出し、コストと利点で比較する。壊してはいけないのは、`~` への
symlink 先や他ホストから参照される実行時パスのような、事実として依存があるものだけ。

- **配置パスは変えない。** 管理機構を差し替える (ghq clone → nix 管理 など) ときも、
  既存のパスは維持してリンク先だけ差し替える。パスは他の設定や手の癖から参照される。
- **独自の機構より標準の仕組みを優先する。** 多少の性能差なら標準側を取る。独自機構は
  積み上がって保守負債になる。実際、`install` の自作スタンプキャッシュ (no-op 0.14s)
  は Nix 自身の eval cache (~3s) を使う形に置き換えて捨てた。自作を提案するなら
  トレードオフとして明示し、差が大きくない限り不採用が既定と考えること。

## Cross-platform

Config must work correctly on **both macOS and Linux**. The same repo is
symlinked into `~` on both, so anything platform-specific has to be resolved at
runtime, not baked in.

- **No hardcoded home paths.** Never write `/home/<user>` or `/Users/<user>`
  literally — home differs per OS (`/home/...` on Linux, `/Users/...` on macOS).
  Prefer `~`, `$HOME`, or an XDG var (`$XDG_DATA_HOME`, etc.). When a tool's
  config format can't expand `~`/env vars, first check for its own template vars
  or another supported way to express a shared path.
  **例外:** 設定形式にパスを共通化して書く方法がなく、かつ OS ごとの絶対パスを
  複数登録しても問題ない場合は、ホームを含む絶対パスを併記して commit してよい。
  この条件を満たす場合、共通化だけを目的とした wrapper や生成・同期機構は作らない。
  判断理由は該当設定の直上に残す。
- Guard OS-specific commands/paths behind an `uname`/`$OSTYPE` check.

## Personal identifiers

公開リポジトリなので、メールアドレスや勤務先の名前・ドメイン (その一部も含む) は
リポジトリに書かない。コメントや CLAUDE.md の例示にも出さない。AWS profile 名のように
それらが識別子になっているものは、gitignore された実行時ファイル
(`~/.config/aws/config` など) から起動時に引く。

`avalanche` (メインの Mac) は ssh を受け付けない。Mac 側にしか効かない変更は
リポジトリに入れたうえで、本人が Mac で `./install` を打つ必要がある。

## Package Management Strategy

Priority order for installing packages:

1. **aqua** (preferred) - Lazy installation, Renovate integration. See `home/.config/aquaproj-aqua/aqua.yaml`
2. **nix / home-manager** - Same config across OSes. See `modules/home-manager/home.nix`
3. **Mac App Store** (`masApps`) - For macOS GUI apps; allows manual upgrade timing
4. **Homebrew** (legacy, migrating away) - Managed declaratively via nix-darwin, not directly

Both masApps and Homebrew casks are configured in `modules/darwin/`.
