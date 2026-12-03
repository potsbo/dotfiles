# flake.nix の hosts 一覧から ~/.ssh/config の Host ブロックを生やす。
# hosts に足せば ssh 先としても勝手に増える。
{ pkgs, lib, hosts, ... }:

{
  programs.ssh = {
    enable = true;
    # ssh 本体は OS のものを使う。macOS の ssh だけが UseKeychain を知っていて、
    # nix の openssh を PATH に置くとそれが隠れて毎回パスフレーズを聞かれる。
    package = null;
    # home-manager の既定値 (ControlMaster 等) はいらない。書いたものだけ出す。
    enableDefaultConfig = false;
    # 手で足す一時的な設定の置き場。gitignore 済み。
    includes = [ "~/.ssh/config.d/*" ];

    # ~/.ssh/config は nix store への symlink なので手では書けない。開いた人 (人でも
    # エージェントでも) が生成元と逃げ道にたどり着けるよう、先頭に書いておく。
    # home-manager に見出し用の口はないので、コメント行を directive の名前として流す。
    # extraOptionOverrides だけが Include や Host ブロックより前に出る。
    extraOptionOverrides = {
      "#" = [
        "このファイルは home-manager が modules/home-manager/hosts.nix から生成している。"
        "nix store への symlink なので手では編集できない。設定を足すならそちらを直して ./install。"
        "このマシンだけの一時的な設定は ~/.ssh/config.d/ に置けば下の Include で読まれる。"
      ];
    } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
      # macOS の ssh は Apple の /etc/ssh/crypto.conf が `KexAlgorithms ^ecdh-sha2-nistp256`
      # で ECDH を先頭に置くので、相手が耐量子のハイブリッド鍵交換を出していても (GitHub が
      # そう) ECDH で繋がる。ssh_config は最初に読んだ値が勝ち、~/.ssh/config は /etc/ssh より
      # 先に読まれるので、ここで置けば Apple の並びは丸ごと使われなくなる。
      #
      # ssh は知らない鍵交換名が 1 つでもあると、Host / Match の中に置いても設定の読み込みで
      # 止まり、どこにも繋がらなくなる。mlkem768x25519-sha256 は OpenSSH 9.9 から。macOS 26 の
      # ssh は 10.0p2 以降 (Apple のソース配布 OpenSSH-354.* の時期から推定) で両方知っているが、
      # 9.8p1 だった macOS 15 初期の ssh では全接続が止まる。古い Mac を足すなら先に `ssh -Q kex`。
      #
      # Linux には入れない。nix の OpenSSH は既定ですでに耐量子が先頭で得るものがなく、
      # graniteridge のように OS の ssh の版をこちらで決められないホストを止める危険だけが残る。
      KexAlgorithms = "^mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com";
    };

    settings =
      lib.mapAttrs
        (_: _: {
          # ここのホストへは Tailscale (100.64.0.0/10) か Cloudflare WARP 経由で入る。
          # どちらも IPv4 なので、AAAA を候補にする理由がない。
          # 一方 graniteridge は素の名前が Tailscale の A に加えて会社側 DNS が返す
          # Cloudflare プロキシの AAAA 2 件にも解決される。ssh は AAAA を先に試すが
          # そこに sshd はいないので、ConnectTimeout を明示する呼び出しでは死んだ
          # 2 件を待ち切ってからでないと Tailscale のアドレスに到達しない。以前使っていた herdr の
          # SSH ブリッジは ConnectTimeout=10 なので 20 秒かかり、その前に接続を諦めていた
          # (手打ちの ssh は ConnectTimeout 無指定で即座に落ちるので気付かない)。
          # 同じ罠は他のホストにも増えうるので、1 ホストの例外にせず全ホストで IPv4 に絞る。
          # HostName を Tailscale の FQDN に固定しても直るが、Tailscale を使わず
          # WARP だけで入る経路 (hosts/raptorlake/README.md) を塞ぐので採らない。
          AddressFamily = "inet";
        })
        hosts
      // {
        "github.com" = {
          User = "git";
          Port = 22;
          HostName = "github.com";
        };

        "*" = {
          # 接続先の侵害から他ホストへ認証を悪用されないよう、必要な接続だけ ssh -A で許可する。
          ForwardAgent = false;
          IdentityFile = if pkgs.stdenv.hostPlatform.isDarwin
            then "~/.ssh/id_secure_enclave"
            else "~/.ssh/id_ed25519";
          # agent には秘密鍵ではなく参照情報を渡す。再起動後も最初の接続で読み込まれ、
          # ssh -A で転送した Linux からの署名依頼も Mac の Secure Enclave を使う。
          AddKeysToAgent = true;
        } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          SecurityKeyProvider = "/usr/lib/ssh-keychain.dylib";
          # 古いファイル鍵が agent に残っていてもそちらで成功してしまわないようにする。
          # Linux では転送された agent の鍵を使うので IdentitiesOnly を指定しない。
          IdentitiesOnly = true;
        };
      };
  };
}
