# zsh の起動ファイル (作業ツリーの home/.zshenv と home/.zshrc) が nix から受け取るものの入口。
# 両ファイルが知っている home-manager 側の名前は、.zshenv が読む env.zsh と .zshrc が読む rc.zsh の
# 2 つだけにして、その先 (どの profile か、どの store path か、どの plugin か) はここで決める
# (.zshenv 末尾の nix-daemon.sh は nix の installer のもので、home-manager が入る前の bootstrap 用)。
# profile の場所はホスト構成で変わり、store path は作業ツリーのファイルに書けないので、以前は
# zsh 側が profile の 2 候補を並べて探したり、plugin を ~ に張ったパスを書いたりしていた。
# それだと同じパスをここと zsh 側の両方で揃え続けることになる。
#
# 代わりに負うのは、ここに書いたものは rebuild するまで効かないこと。一度決めたら動かさない
# ものだけを置き、よく触る設定は .zshrc に残す。
#
# xdg.dataFile でなく home.file で ~/.local/share に固定するのは、XDG_* を定義するのが env.zsh
# 自身で、.zshenv はそれを読む前に場所を知っている必要があるから。
#
# programs.zsh (home-manager 標準) を使わないのは、programs.zsh が ~/.zshrc を生成し、作業ツリーを
# 直接指す .zshrc (dotfiles.nix) とぶつかるから。store path を環境変数で渡さないのは、
# hm-session-vars の guard を継いだ長寿命プロセスの下で古い path が残り、GC で消えうるから。
{ config, lib, pkgs, ... }:

let
  plugins = [
    "${pkgs.zsh-defer}/share/zsh-defer/zsh-defer.plugin.zsh"
    # derivation はここに移さない。Renovate (git-refs) と autofix の nix-update が pkgs/ しか見ない。
    "${pkgs.callPackage ../../pkgs/evalcache.nix { }}/share/evalcache/evalcache.plugin.zsh"
  ];

  # store path ではなく profile のパスを使う。starship init はこのパスを PROMPT に埋め込むので、
  # store path だと、starship を上げた後に GC で古い世代が消えたとき、それより前から開いている
  # シェルの prompt が壊れる。profile のパスは世代をまたいで生きている。
  profileBin = "${config.home.profileDirectory}/bin";

  # Linux に Homebrew は無いので、実行時に調べず darwin の rc.zsh にだけ入れる。
  brewShellenv = lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
    # brew
    # `brew shellenv` を毎回呼ぶと 84ms かかる (brew 本体が bash の大きなスクリプトで、
    # さらに出力の中で /usr/libexec/path_helper を fork する)。出力をキャッシュする。
    #
    # 素の evalcache ではキャッシュが古くなっても気づけない。キャッシュキーがコマンド
    # 文字列だけなので、Homebrew 側が出力を変えても無効化されない。そこで出力を決める
    # ファイルの mtime を引数に混ぜてキーにする。evalcache は NAME=VALUE も含めて
    # ハッシュを取るので、Homebrew が更新されればキーが変わって勝手に取り直す。
    # 一度手で展開した値を置く案もあったが、ずれを doctor で人が確認する形になるので
    # やめた (25ms の差より、同期が自動で保たれるほうを取る)。
    #
    # PATH= を前置するのは brew の no-op 対策。PATH の先頭が既に homebrew だと
    # brew は「設定済み」と判断して何も出力せず、空のキャッシュができる。マルチプレクサの
    # pane のように親から環境を継いだシェルで実際に起きる。
    #
    # darwin でも /opt/homebrew の有無は見る。nix-darwin は Homebrew 本体を入れないので、
    # 入れる前の Mac でもシェルが起動できるように。
    if [ -d "/opt/homebrew" ]; then
      zmodload -F zsh/stat b:zstat
      # zstat は + オプションを 1 つしか取らないので mtime だけ。更新されれば必ず動く。
      zstat -A _brew_key +mtime /opt/homebrew/Library/Homebrew/cmd/shellenv.sh /opt/homebrew/etc/paths
      _evalcache BREW_SHELLENV="''${(j:-:)_brew_key}" PATH=/usr/bin:/bin /opt/homebrew/bin/brew shellenv zsh
      unset _brew_key
    fi
  '';
in
{
  # starship は aqua でなく nix で入れる。プロンプト 1 回で 2 回 (左右)、起動時はさらに 1 回
  # 呼ばれるので、aqua-proxy が呼び出しごとに足す ~12ms (config と registry の読み込み) が
  # そのまま効く。実測で shell の起動が 78ms → 42ms (phoenix)。aqua.yaml に戻さないこと。
  # rc.zsh が profile の starship を呼ぶので、入れる場所もここに置く。
  programs.starship.enable = true;

  home.file = {
    ".local/share/zsh/env.zsh".text = ''
      . ${config.home.profileDirectory}/etc/profile.d/hm-session-vars.sh
    '';

    # checkPhase で plugin を実際に読んでみる。nixpkgs が zsh-defer のレイアウトを変えたときに、
    # 全部のシェルが起動時に壊れる代わりに rebuild が落ちる。Mac は ssh できず手で直すことに
    # なるので、壊れるなら rebuild の時点で止めたい。rc.zsh を丸ごと読まないのは、starship の
    # 行が build の外 (profile と ~/.cache) に依存し、sandbox の無い Mac の build では結果がホストの
    # 状態で変わるから。
    ".local/share/zsh/rc.zsh".source = pkgs.writeTextFile {
      name = "zsh-rc.zsh";
      text = ''
        # 未設定だと evalcache は ~/.zsh-evalcache に書く。
        ZSH_EVALCACHE_DIR="${config.xdg.cacheHome}/zsh/evalcache"
        ${lib.concatMapStrings (p: "source ${p}\n") plugins}
        # starship は cache のみ。プロンプト表示に必要なので defer しない。
        # PATH を profile だけにして init を呼ぶ。init は PATH で見つけた starship のパスを PROMPT に
        # 埋め込むので、PATH 上に aqua の古い shim (aqua は設定から消したパッケージの shim を消さない)
        # が残っていると、毎プロンプト aqua-proxy 経由になる。
        # 先に RPS1 を set しておくのは、この後 .zshrc で呼ぶ zsh-defer が「RPS1 が未設定なら RPS1=」
        # をするから。starship が代入する RPROMPT は中身を RPS1 と共有するが、$+RPS1 は 0 のままで、
        # そのままだと右 prompt が空にされる。
        RPS1=
        _evalcache PATH=${profileBin} ${profileBin}/starship init zsh

        ${brewShellenv}
      '';
      checkPhase = ''
        ${pkgs.zsh}/bin/zsh -fc 'for p in "$@"; do source "$p" || exit 1; done; whence zsh-defer _evalcache >/dev/null' \
          zsh ${lib.escapeShellArgs plugins}
      '';
    };
  };
}
