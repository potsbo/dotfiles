---
name: maintenance
description: この dotfiles の定期メンテナンス。独自に書いている箇所のうち公式の仕組み (nixpkgs、home-manager / nix-darwin / NixOS の option、aqua の standard registry、Homebrew の公式 cask、Renovate の組み込み manager) に寄せられるものを寄せ、upstream が直したので要らなくなった回避策を消し、止まっている Renovate の PR の原因を main 側で取り除く。/maintenance で呼ばれたとき、「メンテナンスして」「公式に寄せられるところを探して」と言われたときに使う。
---

# maintenance

upstream が変わると、手元で独自に書いていたものが要らなくなることがある。公式の
仕組みが追いついたとき (cb2fb8be で Rex.app を公式 cask に移したのがその例) と、
待っていた修正が upstream に入ったときだ。この skill はそれを探して寄せる。
版の追従そのものは Renovate がやる。ここでは、Renovate の PR が止まっているときに
その原因を取り除く (「止まっている Renovate の PR」)。

この skill を呼ぶこと自体が、管理の仕方を変えてよいという明示の依頼にあたる
(CLAUDE.md「Changing how something is managed」の例外)。それでも、配置パスのように
事実として依存があるものは壊さない。

## 前回までの判断

台帳は持たない。判断は、それが効いている設定の直上にコメントで書いてある
(CLAUDE.md「Recording decisions」)。

- 公式の方法を使わない理由が書いてあれば、その理由がまだ成り立つかだけを確かめる。
  成り立つなら触らない。
- 外してよくなる条件 (「直ったら消す」と issue / PR の URL など) が書いてあれば、
  その条件が満たされたかを確かめる。
- 何も書いていなければ、まだ誰も検討していない。

## 探すもの

公式側の現状は推測で決めず、実際に引いて確かめる。

1. **回避策の解除条件**:
   `git grep -nE '直ったら|出なくなったら|追いついたら|github\.com/[^/ ]+/[^/ ]+/(issues|pull)/[0-9]+'`。
   issue / PR の状態は `gh issue view` / `gh pr view` で見る。closed でも、修正が
   いま lock している版に入っているかまで確かめる (nixpkgs や home-manager なら
   flake.lock の rev に含まれるか、aqua なら pin している版以降か)。
2. **aqua の local registry**: `home/.config/aquaproj-aqua/aqua.yaml` の
   `registry: local` と、その定義の `registry.yaml`。standard registry 側は aqua.yaml で
   pin している ref で引く:
   `gh api 'repos/aquaproj/aqua-registry/contents/pkgs/<owner>/<repo>/registry.yaml?ref=<ref>'`。
3. **自前の package**: `pkgs/`。nixpkgs に入っていれば置き換えの候補
   (`nix eval --inputs-from . nixpkgs#<name>.version`)。
4. **手で置いている設定ファイルと activation script**: `home/.config/` と
   `modules/` の `home.activation`。home-manager / nix-darwin / NixOS に相当する option が
   あれば候補 (`nix eval .#homeConfigurations.graniteridge.options.programs --apply builtins.attrNames`)。
   ただし `home/.config` はディレクトリごと repo の作業ツリーを指していて、ツールが
   書き換えた設定を git status で気づけるようにしてある (`modules/home-manager/dotfiles.nix`)。
   store に生成する形へ移すとそれが崩れるので、ツールが自分で設定を書き換えないものに限る。
5. **Homebrew** (`modules/darwin/apps.nix` の `brews` / `casks`): 公式 cask や nixpkgs、
   aqua に移せるもの。移す先は CLAUDE.md「Package Management Strategy」の優先順に従う。
6. **Renovate の `customManagers`** (`renovate.json`): 組み込みの manager や公式の
   preset で拾えるようになったもの。

## 寄せるかの判断

次をすべて満たすときに寄せる。

- 公式側で同じことができる (挙動の差まで確かめた)
- 直上のコメントに書かれた理由が崩れない
- 配置パスが変わらない (CLAUDE.md「配置パスは変えない」)
- macOS と Linux の両方で成り立つ

寄せないと決めたら、その理由を設定の直上にコメントで書く。次の回はそれを読んで飛ばす。
公式の方法がまだ無いだけのものには書かない。upstream に入るかもしれないので、次の回にも
調べ直すのが正しい。

## 止まっている Renovate の PR

Renovate の PR は CI が落ちると automerge されずに残る。開いている PR とその check を
`gh pr list --author app/renovate --state open` と `gh pr checks <番号>` で見る。
Dependency Dashboard (issue #26) の Rate-Limited と Edited/Blocked の節も見る。Rate-Limited は
順番待ちなので、何日も残っているものだけを扱う。ダッシュボードは Renovate が次に走るまで
更新されず、merge 済みの PR が Open に残っていることもあるので、PR の状態は gh で確かめる。
落ちた理由は `gh run view <run id> --log-failed` で読む。

直すのは main 側で、PR の branch には触らない (CLAUDE.md「Renovate の PR」)。原因を main で
取り除けば、automerge の PR は base が進んだのを見て Renovate が rebase し、CI が流れ直す。
automerge でない PR は、本人が PR 本文の rebase/retry の checkbox を付ける必要があるので、
報告に書く。

- upstream の一時的な欠落 (その版だけ asset が無い、など) は、次の版で直ることが多い。
  直さずに待つと決めてよい。その場合は、何が欠けていて、何を待っているかを報告に書く。
- 直し方が使い方の前提に関わるとき (checksum を取る OS / arch を狭める、など) は、
  これからどのホストを使うかは本人しか知らないので、案を報告に書いて決めてもらう。

## 進め方

- 1 件ごとに 1 commit にする。外れていたら revert で戻せるようにするため。
- commit までで止める。push はこの skill と切り離して本人がやるので、push するかどうかは
  考えず、報告にも書かない。
- commit の前に `task check` を通し、このホストで `rebuild` して効いたことを確かめる。
- このホストの構成に入らない変更は、`task check` の eval までしか確かめられない。
  とくに Mac 側 (`modules/darwin/`、`isDarwin` の分岐) は ssh で入れないので、commit した
  うえで「Mac で `./install` が要る」と報告に分ける。
- Renovate の PR (branch `renovate/*`) には触らない。

## 報告

最後に次を分けて並べる。

1. 寄せたもの: commit と、何を何に寄せたか
2. 寄せないと決めて、理由をコメントに書いたもの
3. 解除条件がまだ満たされていない回避策と、待っている issue / PR の状態
4. Mac で確かめる必要があるもの
5. 止まっている Renovate の PR: 落ちている理由と、main で直したか、待つか、本人に決めてもらうか
