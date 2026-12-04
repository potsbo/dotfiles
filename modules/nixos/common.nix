# 全 NixOS ホスト共通の土台。関心ごとの設定は同階層のモジュールに分けてあり、
# ここからまとめて import する。常時稼働かラップトップかは flake.nix の hosts で決まる。
{ config, pkgs, lib, ... }:

{
  imports = [
    ./sshd.nix
    ./network.nix
    ./oom-resilience.nix
    ./docker.nix
    ./desktop.nix
    ./server.nix
    ./laptop.nix
    ./specialisation-marker.nix
  ];

  # flake.nix の hosts から渡る役割。入力は role ひとつで、他は導出 (readOnly)。
  # 電源 (蓋で寝る / 常時稼働) と GUI の有無を別々の bool にすると、意味のない
  # 組 (常時稼働なのに蓋で寝る、headless の laptop) が書けてしまうので enum にした。
  options.host = {
    role = lib.mkOption {
      type = lib.types.enum [ "laptop" "workstation" "server" ];
      description = ''
        laptop:      蓋を閉じたらサスペンド。GUI あり
        workstation: 常時稼働 (サスペンドしない)。GUI あり
        server:      常時稼働。headless
      '';
    };
    alwaysOn = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      default = config.host.role != "laptop";
      description = "常時稼働 (サスペンドしない)。server.nix が見る";
    };
    laptop = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      default = config.host.role == "laptop";
      description = "蓋を閉じたらサスペンド。laptop.nix が見る";
    };
    desktop = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      default = config.host.role != "server";
      description = "GUI 一式 (desktop.nix, xremap) を入れる";
    };
  };

  config = {
    nix.settings.experimental-features = [ "nix-command" "flakes" ];
  
    nixpkgs.config.allowUnfree = true;
  
    # Bootloader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;
  
    # Set your time zone.
    time.timeZone = "Asia/Tokyo";
  
    # Select internationalisation properties.
    i18n.defaultLocale = "en_US.UTF-8";
    i18n.supportedLocales = [
      "en_US.UTF-8/UTF-8"
      "en_CA.UTF-8/UTF-8"
      "ja_JP.UTF-8/UTF-8"
      "C.UTF-8/UTF-8"
    ];
  
    security.sudo = {
      enable = true;
      wheelNeedsPassword = false;
    };
  
    # パスワードは宣言していない (initialPassword も hashedPassword も置かない)。
    # ハッシュを平文でリポジトリに置きたくないのが理由で、mutableUsers のまま
    # 実機で passwd する運用にしている。
    # 代償として、新規インストール直後はパスワードが存在せず GDM でログインできない。
    # SSH は AuthorizedKeysCommand が GitHub から鍵を引くので入れるので、
    # 入れ直した直後は ssh してから `sudo passwd potsbo` すること。
    users.users.potsbo = {
      uid = 1000;
      isNormalUser = true;
      description = "Shimpei Otsubo";
      extraGroups = [ "networkmanager" "wheel" "docker" "onepassword-cli" ];
      shell = pkgs.zsh;
    };
  
    programs = {
      zsh.enable = true;
      # system の /etc/zshrc が実行する compinit を無効化する。既定では -d なしで
      # ~/.zcompdump を毎ログイン生成してしまうため。補完初期化は user の .zshrc が
      # `compinit -d $XDG_CACHE_HOME/zsh/...` で XDG 配下に行う。
      zsh.enableGlobalCompInit = false;
      nix-ld.enable = true;
      nix-ld.libraries = with pkgs; [
        readline
        krb5.lib
        alsa-lib
        # mason が入れる .NET 製のバイナリ (marksman) は ICU を dlopen し、無いと起動直後に
        # abort する。DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 でも起動はするが、
        # ツールごとに env を足すことになるので、普通の Linux と同じく ICU を見せる。
        icu
      ];
      mosh.enable = true;
      _1password.enable = true;
      # rclone mount (FUSE) support
      # 26.11 で programs.fuse が opt-in 化した。DE 側の xdg-portal などが暗黙に有効化する
      # ことがあるが、それに頼ると DE を変えたときに setuid fusermount3 ごと消えて
      # rclone mount が黙って失敗する。依存を明示しておく。
      fuse.enable = true;
      fuse.userAllowOther = true;
    };

    environment.systemPackages = with pkgs; [
      git
    ];
  
    # Keep user services running after logout (for rclone mount)
    users.users.potsbo.linger = true;
  
    system.stateVersion = "25.11";
  };
}
