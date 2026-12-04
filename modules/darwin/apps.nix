_:

# macOS の GUI アプリ (Homebrew cask / Mac App Store) の宣言。
# brew / mas の確認は遅く、`rebuild` で毎回挟まると鬱陶しいので
# 本体の default.nix から切り離し、`apps` コマンド (home/.local/bin/apps) が
# 使う `<host>-apps` 構成でだけ読み込む。
{
  homebrew = {
    enable = true;
    onActivation = {
      # zap: 宣言から外したアプリを削除する際に設定ファイルも一緒に削除
      # uninstall: アプリのみ削除、設定は残る
      cleanup = "zap";
      # false: `brew update` は手動で実行し、意図したタイミングでのみバージョンを上げる
      autoUpdate = false;
      # false: `apps` は足した / 消したアプリの反映だけにする。true だと
      # `brew bundle` が Mac App Store のアプリ (Word など) まで毎回上げにいき、
      # 遅いうえに更新のタイミングを選べない。`brew bundle` の upgrade 抑止は
      # `--no-upgrade` 一つで cask と mas を分けられないので、cask も含めて
      # 止めている (Chrome / VS Code / Slack などは自前で更新する)。
      # 上げたいときは `brew upgrade` / `mas upgrade` を手で打つ。
      upgrade = false;
    };
    # libomp は nix に移さない。LightGBM は build 時に `brew --prefix libomp` で探し、
    # build した dylib の rpath にも /opt/homebrew/opt/libomp/lib を入れる (LightGBM の
    # CMakeLists.txt)。nix の libomp では pip で入れた LightGBM が実行時に見つけられない。
    brews = [
      "libomp" # LightGBM 等の機械学習ライブラリのビルドに必要
    ];
    masApps = {
      "Amazon Kindle" = 302584613;
      "Amphetamine" = 937984704;
      "Magnet" = 441258766;
      "Microsoft Excel" = 462058435;
      "Microsoft PowerPoint" = 462062816;
      "Microsoft Word" = 462054704;
      "Slack" = 803453959;
      "Windows App" = 1295203466;
    };
    casks = [
      "karabiner-elements"
      "visual-studio-code"
      "google-chrome"
      "google-japanese-ime"
      "keyboard-cleaner"
      "zoom"
      "dash"
      "docker-desktop"
      "1password"
      "notion"
      "notion-calendar"
      "obsidian"
      "font-monaspice-nerd-font"
      "tailscale-app"
      "chatgpt"
      "claude"
      "devin-desktop"
      "pgadmin4"
      "plaud"
      # niri (Linux 側の WM) と同じスクロール型タイリングを macOS でも使うための試用。
      # niri 自体は Wayland コンポジタなので移植版は存在せず、体験を再実装したものから
      # 選ぶことになる。候補は PaperWM.spoon (Hammerspoon 上、枯れている) / Paneru
      # (niri に一番近いが nixpkgs にも cask にも無く入手経路を自作する必要がある) /
      # これ。署名 + notarize 済みで cask から入る配布品質を取った。
      #
      # 設定は流用できない。niri の KDL を読めるものは無いので、移すのは
      # docs/keymap.md の仕様のほう。ただし niri 側で手のかかっている格子配置
      # (niri-place.sh) と画面をまたぐ移動は macOS では Magnet の担当なので、
      # 移植が要るのは列の操作だけ。
      #
      # cask が arm64 かつ macOS 26 以降を要求する。blizzard がこれを満たさない間は
      # あちらで `apps` が落ちるので、そのときはホスト別に分ける。
      "omniwm"
      # ランチャー。Raycast から置き換えた。ネイティブ実装 (SwiftUI/AppKit) で常駐が軽い。
      # omniwm と同じく arm64 + macOS 26 以降を要求する。
      "tinycast"
      # .md を Finder の Quick Look (Space) で整形表示する。見るだけのために VS Code などの
      # IDE を起動しないための選択。MarkEdit は編集が主で、プレビューも拡張頼みだったので不採用。
      # 初回はアプリを一度起動し、システム設定で Quick Look 拡張を有効にする必要がある。
      # rex でリモートの md を見るときにも便利。消すならその代わりを用意してから。
      "qlmarkdown"
      # JSON / YAML / ソースコードを Quick Look でハイライト表示する。qlmarkdown と同じ作者で
      # 設定の作りも同じ。JSON の整形は標準ではしないので、前処理を default.nix の
      # CustomUserPreferences で入れている。初回は qlmarkdown と同じく一度起動して拡張を有効にする。
      "syntax-highlight"
      # CLI だが aqua では入れない。release tarball が署名の xattr を pax ヘッダに含み、
      # aqua の展開がそれを ._* ファイルとして .app 内に書き出して署名を壊すため、
      # 起動直後に SIGKILL される (edeae8c2)。cask は macOS の展開を使うので署名が残る。
      # nixpkgs には無い。
      "terminal-browser"
      # Rex。公式 flake は macOS 向けに CLI しか出さず、サーバを同梱する Rex.app が無いので
      # cask で入れる。cask は `rex` を app 内の CLI にリンクするので、CLI が app と同じ版になる
      # (flake の CLI を入れない理由は modules/home-manager/rex.nix)。
      #
      # 手で入れた Rex.app が既にあるホストでは「既に App がある」で落ちるので、一度
      # `brew install --cask --adopt rex-app` で引き取らせる。auto_updates な cask なので
      # 版を照合せず、入っている app をそのまま使う。
      #
      # zap は ~/.config/rex を消す。~/.config はこの repo の home/.config なので、ここから
      # 外すと cleanup = "zap" で init.lua がゴミ箱に行く。外すなら先に `brew uninstall` する。
      "rex-app"
    ];
  };
}
