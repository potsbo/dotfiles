{ user, pkgs, ... }:

{
  imports = [ ./spotlight.nix ];

  # nix は公式 installer で入れているので nix-darwin に nix.conf ごと管理させる
  # (Determinate installer なら nix.enable = false が要る)。初回 switch は既存の
  # /etc/nix/nix.conf があると止まるので、手で退避してから rebuild を流す:
  #   sudo mv /etc/nix/nix.conf /etc/nix/nix.conf.before-nix-darwin
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  # NixOS (modules/nixos/common.nix) と standalone home (flake.nix の mkHome) に揃える。
  # home.nix の packages は全ホスト共通なので、ここだけ拒むと unfree を足したときに darwin だけ eval が落ちる。
  nixpkgs.config.allowUnfree = true;
  # ログインシェルを NixOS (modules/nixos/common.nix) と同じ nix の zsh にする。
  # 宣言しないと Apple の /bin/zsh のままで、PATH 上の zsh (nix) と版がずれる。
  # nix-darwin が UserShell を書くのは knownUsers に入れたユーザーだけ。既存ユーザーに
  # 対しては UserShell と PrimaryGroupID (既定 20 = staff、macOS の既定と同じ) を
  # 書き直すだけで、作り直しはしない。uid が実機と食い違うと警告を出して飛ばすので、
  # そのときは `id -u` の値に合わせる (doctor の login shell が missing になる)。
  users.knownUsers = [ user ];
  users.users.${user} = {
    # home-manager (darwinModules) がユーザーのホームを要求する
    home = "/Users/${user}";
    uid = 501; # macOS で最初に作ったユーザー
    shell = pkgs.zsh;
  };
  # /etc/shells に載せる (NixOS は programs.zsh.enable が載せる)。chsh などは載っていない
  # シェルを不正扱いする。nix-darwin は /etc/shells が macOS 標準の中身のときだけ
  # 置き換えるので、手で書き足してあると activation が止まる。そのときは退避してから rebuild。
  environment.shells = [ pkgs.zsh ];

  # /etc/zshrc で compinit を走らせない。NixOS (modules/nixos/common.nix) と同じ理由で、
  # -d なしの compinit が ~/.zcompdump を作り、.zshrc の compinit と二重になる。
  # bashcompinit も NixOS の既定 (off) に揃える。.zshrc は bash 形式の補完を使っていないし、
  # compinit 抜きで bashcompinit だけ走らせると compdef が無い状態で呼ばれる。
  programs.zsh = {
    enableGlobalCompInit = false;
    enableBashCompletion = false;
  };

  # Homebrew 本体 (/opt/homebrew)。入れるアプリは apps.nix で、`apps` でだけ揃える。
  # 公式 install.sh を curl で流す代わりに、版を flake.lock で固定して置く。
  nix-homebrew = {
    enable = true;
    inherit user;
    # 公式 install.sh で入れた既存の /opt/homebrew を引き取る。消えるのは brew 自身の
    # git checkout だけで、Cellar / Caskroom に入れたものは残る。
    autoMigrate = true;
    # 既定値だが、false にしない理由を残すために書く。false にすると formula / cask の
    # 定義を API でなく tap から読むようになり、homebrew-core / homebrew-cask の巨大な
    # repo を flake input として持つことになる。
    mutableTaps = true;
    # 既定値だが、キャッシュしない理由を残すために書く。/etc/zshrc で毎回 `brew shellenv`
    # を呼ぶ (21ms)。以前は evalcache でキャッシュしていたが、brew の更新を拾うキャッシュキーを
    # 自前で保守することになる。版を flake.lock で固定した今、21ms はそれに見合わない。
    enableZshIntegration = true;
  };

  environment.etc."sudoers.d/${user}".text = ''
    ${user} ALL=(ALL) NOPASSWD: ALL
  '';

  system = {
    primaryUser = user;
    stateVersion = 5;

    # ディスプレイ解像度は nix-darwin では設定できないため、手動で "More Space" に変更する
    # System Settings > Displays > More Space
    defaults = {
      dock.autohide = true;
      finder.AppleShowAllFiles = true;

      NSGlobalDomain = {
        KeyRepeat = 1;
        InitialKeyRepeat = 15;
      };

      menuExtraClock.ShowSeconds = true;

      trackpad.Clicking = true;

      CustomUserPreferences = {
        ".GlobalPreferences" = {
          "com.apple.trackpad.scaling" = 2;
          AppleLanguages = [ "en-US" "ja-JP" ];
        };
        "com.apple.AppleMultitouchTrackpad" = {
          Clicking = true;
        };
        "com.apple.dock" = {
          showAppExposeGestureEnabled = true;
          expose-group-apps = true;
        };
        # Chrome 内蔵の DNS client を切って macOS の resolver (mDNSResponder) に戻す。
        # 内蔵 client は起動時に読んだ resolver 設定を持ち続けるので、Tailscale の
        # split DNS (MagicDNS の 100.100.100.100) が付いたり外れたりすると古い設定の
        # まま NXDOMAIN を返し続け、回線が戻っても Chrome だけ名前を引けない状態が残る。
        # DoH も MagicDNS 名を引けなくなるので併せて切る。
        "com.google.Chrome" = {
          BuiltInDnsClientEnabled = false;
          DnsOverHttpsMode = "off";
          # 以下の NSUserKeyEquivalents は System Settings > Keyboard > App Shortcuts と同じもの。
          # サイドバーの出し入れを cmd+b に揃える (docs/keymap.md A14)。メニュー項目名で照合
          # するので、開閉で名前が変わるアプリは両方の名前に付ける。キーごと上書きするので、
          # GUI で足した App Shortcuts は rebuild で消える。
          # Chrome の項目名は開閉で変わらない。
          NSUserKeyEquivalents."Collapse Vertical Tabs" = "@b";
        };
        "notion.id".NSUserKeyEquivalents."Show/Hide Sidebar" = "@b";
        "com.apple.finder".NSUserKeyEquivalents = {
          "Hide Sidebar" = "@b";
          "Show Sidebar" = "@b";
        };
        # Safari と Preview は入れない。sandbox アプリで設定がコンテナにあり TCC で守られて
        # いて、Full Disk Access の無い activation から書くと失敗する (user defaults で
        # "Could not write domain" になり switch ごと止まる)。
        # Syntax Highlight (apps.nix) の Quick Look で JSON を整形してから表示する。
        # jq は nix store のものを直に指す。Quick Look の XPC はログインシェルの PATH を
        # 持たないので aqua の shim は引けず、/usr/bin/python3 は Command Line Tools が
        # 無いと動かない。XPC は sandbox されていないので /nix/store は実行できる。
        # 壊れた JSON や JSONC (コメント入り) で jq が落ちるとプレビューごとエラーになるので、
        # そのときは原文を返す。jq の出力を一度溜めるのは、複数値の途中で落ちたときに
        # 部分出力と原文が二重に出ないようにするため。
        # `$targetHL` を引用符で囲まないのは、アプリが前処理の書式として空白区切りの
        # `$targetHL` を要求するため (zsh の eval なので空白入りのパスでも分割されない)。
        # キーごと上書きするので、GUI で他の形式に付けた個別設定は rebuild で消える。
        # 足したくなったらここに書く。
        # ドメイン名でなくパスで書くのは、アプリが sandbox されていてコンテナがあるため。
        # `defaults write <bundle id>` はコンテナ側の plist に書き (初回起動時に macOS が
        # ~/Library/Preferences のものをコンテナへ移しもする)、sandbox の外で描画する XPC
        # は ~/Library/Preferences しか読まないので、ドメイン名だと設定が効かない。
        "~${user}/Library/Preferences/org.sbarex.SourceCodeSyntaxHighlight" = {
          # プレビュー末尾の作者クレジットを出さない。
          about = false;
          "uti-settings" = {
            "public.json" = {
              preprocessor = "${pkgs.writeShellScript "ql-json-pretty" ''
                if out=$(${pkgs.jq}/bin/jq . "$1" 2>/dev/null); then
                  printf '%s\n' "$out"
                else
                  cat "$1"
                fi
              ''} $targetHL";
            };
          };
        };
        # Cmd+Shift+Space の入力ソース切り替えを無効化 (WezTerm QuickSelect で使うため)
        "com.apple.symbolichotkeys" = {
          AppleSymbolicHotKeys = {
            # 61 = "Select next source in Input menu"
            "61" = { enabled = false; };
            # 64 = "Show Spotlight search"
            "64" = { enabled = false; };
            # 52 = "Turn Dock hiding on/off" (Cmd+Option+D)。docs/keymap.md の G1 に充てる。
            # Karabiner が先にキーを食うので通常は届かないが、Karabiner が止まっているときに
            # 押して Dock が黙って隠れる事故を防ぐ。
            "52" = { enabled = false; };
          };
        };
      };
    };
  };

  # ファイルの既定アプリ。GUI (Finder の「情報を見る」) で直しても、Chrome が自分を
  # PDF の handler に登録し直していつの間にか戻るので、rebuild のたびに書き戻す。
  # LaunchServices の DB はユーザーごとで、書くには lsd のあるユーザーセッションが
  # 要るため、root の activation から launchctl asuser でユーザーとして叩く
  # (nix-darwin の defaults も同じ形で書いている)。
  system.activationScripts.postActivation.text = ''
    launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- \
      ${pkgs.duti}/bin/duti -s com.apple.Preview com.adobe.pdf all
  '';

  # GitHub の公開鍵で SSH できるようにする (NixOS の common.nix と同等)
  services.openssh = {
    enable = true;
    extraConfig = ''
      PubkeyAuthentication yes
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      AuthorizedKeysCommand ${pkgs.writeShellScript "gh-authorized-keys" ''
        # 同名の第三者 GitHub アカウントを別の Unix ユーザーの認証元にしない。
        [ "$1" = potsbo ] || exit 0
        exec /usr/bin/curl -fsSL --connect-timeout 5 --max-time 10 https://github.com/potsbo.keys
      ''} %u
      AuthorizedKeysCommandUser nobody
    '';
  };
}
