# リポジトリの home/ を ~ に張る symlink。lib/recipe.rb (mitamae) の置き換え。
#
# store を経由せず、リポジトリの作業ツリーを直接指す。ツールが ~/.config 配下に
# 書いた設定がそのまま git status に現れて気づける、というのが今の運用の要で、
# store (読み取り専用) へのリンクにするとそれが壊れる。
#
# ディレクトリ (.config など) とファイルで張り方が違う:
#
# - ファイルは home.file + mkOutOfStoreSymlink。home-manager の標準機能。
# - ディレクトリは activation script で ln -sfn する。home.file で ~/.config を
#   丸ごと symlink にすると、home-manager 自身が ~/.config 配下に生成するファイル
#   (starship.toml, systemd の user unit, environment.d) を「$HOME の外」と判定して
#   ビルドが落ちる。ln で張った symlink ならそれらは今までどおり symlink 越しに
#   リポジトリ側へ落ちる (gitignore 済み)。.config を丸ごと 1 本にするのは
#   「知らないファイルが追加されたときに気づく」ためで、個別リンクにはしない。
#
# 例外は aqua の設定だけ (aqua.nix)。作業ツリーを直接指すと conflict marker が
# そのまま実行時の設定になり、aqua 管理のコマンドが全部落ちるため store 経由にしてある。
{ config, lib, pkgs, ... }:

let
  inherit (config.lib.file) mkOutOfStoreSymlink;
  repoHome = "${config.home.homeDirectory}/src/github.com/potsbo/dotfiles/home";

  dirLinks = [
    ".config"
    ".local/bin"
    ".ssh"
    # ファイルだが home.file にしない。home.file の symlink は store を 2 段経由してから
    # repo に着き、Claude Code は 1 段だけ辿った先 (store) に一時ファイルを書こうとして
    # EROFS で落ちる (/effort などの設定保存)。ln で repo を直接指せば書ける。
    ".claude/settings.json"
  ];

  fileLinks = [
    ".zshenv"
    ".zshrc"
    # .claude はセッション状態などが多いのでディレクトリごとはリンクせず、管理するファイルだけ張る。
    ".claude/claude-powerline.json"
    # ~/.claude/skills には他の仕組みが置く skill (synced、hunk-review) もあるので、自分の skill も 1 ファイルずつ張る。
    ".claude/skills/express-scan/SKILL.md"
    # .codex もセッション状態などを含むため、設定ファイルだけ管理する。
    ".codex/config.toml"
    # 全セッション共通の指示。Claude Code 用の ~/.claude/CLAUDE.md も同じファイルを指す。
    ".codex/AGENTS.md"
  ];
in
{
  home = {
    file = lib.genAttrs fileLinks (path: { source = mkOutOfStoreSymlink "${repoHome}/${path}"; })
      // {
        ".claude/CLAUDE.md".source = mkOutOfStoreSymlink "${repoHome}/.codex/AGENTS.md";
        # go/src -> ~/src
        "go/src".source = mkOutOfStoreSymlink "${config.home.homeDirectory}/src";
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin (lib.genAttrs
        (map (app: "Library/Application Support/${app}/User/settings.json") [ "Cursor" "Code" ])
        (_: { source = mkOutOfStoreSymlink "${repoHome}/.config/cursor/user/settings.json"; }));

    activation = {
      # writeBoundary より前に張るのは、この後の linkGeneration が
      # ~/.config/starship.toml 等を symlink 越しに書くため。
      #
      # 新規マシンで ~/.config や ~/.ssh が実ディレクトリとして先にできていると
      # (NixOS の activation が ~/.config/mozc を作る、ssh が known_hosts を作る)、
      # ln -T が "cannot overwrite directory" で止まる。中身をリポジトリ側の home/ へ
      # mv してから rebuild を打ち直す。黙って中にリンクを作られるより失敗する方を選ぶ。
      linkDotfileDirs = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
        for rel in ${lib.escapeShellArgs dirLinks}; do
          run mkdir -p "$(dirname "$HOME/$rel")"
          run ln -sfnT "${repoHome}/$rel" "$HOME/$rel"
        done
      '';

      # nix に GitHub のトークンを渡す (home/.config/nix/nix.conf が include する)。
      # 未認証だと GitHub API が 60 req/hour で、nix flake update が 403 で落ちる。
      # gh を使うので新規に PAT を発行しなくてよい。gh 未認証なら黙って飛ばす。
      # 書き込み先は ~/.config ではなくリポジトリ側 (同じ場所を指す symlink だが、
      # gitignore 済みの実体として置く)。トークンをログに出さないよう run は使わない。
      # nix.settings.access-tokens に書かないのは、トークンが誰でも読める store に入るから。
      writeNixGithubToken = lib.hm.dag.entryAfter [ "installPackages" ] ''
        if [ -z "''${DRY_RUN:-}" ] && token="$(${config.aqua.exec} exec -- gh auth token 2>/dev/null)" && [ -n "$token" ]; then
          (umask 077; printf 'access-tokens = github.com=%s\n' "$token" >"${repoHome}/.config/nix/access-tokens.conf")
        fi
      '';

      # Hunk (hunk.dev) 同梱のレビュースキルを user skill として全 repo に見せる。
      # これが無いと別 repo で Hunk セッションを認識できずエージェントが暴走する。
      # 実体パスは OS とバージョンで変わるため hardcode せず `hunk skill path` で
      # 毎回解決し、現在インストール済みの版へ貼り直す。hunk は aqua の lazy install
      # なので aqua exec 経由で叩く。aqua か hunk が未導入なら no-op。
      #
      # 公式の `npx skills add modem-dev/hunk -g` は使わない。rebuild の外で打つ命令型の
      # 導入で、node も要る。`hunk skill path` を symlink する形も公式ドキュメントにある
      # 方法で、aqua の設定は rebuild でしか変わらないので、hunk の版と貼り直しはずれない。
      linkHunkReviewSkill = lib.hm.dag.entryAfter [ "installPackages" ] ''
        if p="$(${config.aqua.exec} exec -- hunk skill path 2>/dev/null)" && [ -n "$p" ]; then
          link="$HOME/.claude/skills/hunk-review"
          if [ "$(readlink "$link" 2>/dev/null)" != "$(dirname "$p")" ]; then
            run mkdir -p "$HOME/.claude/skills"
            run ln -sfn "$(dirname "$p")" "$link"
          fi
        fi
      '';
    };
  };
}
