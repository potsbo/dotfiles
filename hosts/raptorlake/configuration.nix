{ config, pkgs, lib, ... }:
{
  imports = [
    ../../modules/nixos/common.nix
    # オフィス据え置きで、家から Tailscale 越しに使う。サスペンドされると
    # 到達できなくなるので laptop ではなく server 扱いにする。
    # WARP 接続中の Mac から入るための Cloudflare 経路 (Tailscale と併存)
    ./cloudflare-access.nix
  ];

  # GeForce RTX 4070 (Ada)。Ada 以降は open kernel module が NVIDIA 推奨で、
  # proprietary module より kernel 更新への追従が速い。
  hardware.graphics.enable = true;
  hardware.nvidia = {
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    open = true;
  };

  services = {
    # videoDrivers は X 用の名前だが、NixOS では nvidia ドライバを有効にする入口が
    # これしかない。
    xserver.videoDrivers = [ "nvidia" ];

    # 冗長性がないのでチェックサム不一致は自動修復されないが、どのファイルが
    # 壊れたかは分かる。壊れたものはクラウドから取り直す。
    #
    # fileSystems を明示するのは、既定だと btrfs な fileSystems を全部拾って
    # / と /var/lib/vm の 2本ぶんの timer が立つため。実体は同じデバイスなので
    # 同じものを 2回 scrub することになる。
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };

    # 電源ボタンを押しても何もしない。2026-12-08 に誰かが触れた単押しで logind が
    # poweroff し、1 時間半止まっていた。このホストは家から使うので、止まると
    # オフィスに行くまで戻せない。
    #
    # わざと止めるなら ssh して `systemctl poweroff`。ssh が届かない・OS が固まった
    # ときは電源ボタンを 4 秒押し続ける。これはチップセットの強制断で OS を介さないので、
    # この設定に関係なく効き、画面もキーボードも要らない (ゲストの Windows ごと電源が
    # 落ちるだけで、きれいには止まらない)。
    #
    # 長押しでだけ止める (HandlePowerKeyLongPress = poweroff) は、書いても効かない。
    # ACPI の電源ボタン (kernel の drivers/acpi/button.c) は押した瞬間に press と
    # release を続けて送るので、logind には押している長さが届かず、5 秒の長押し判定が
    # 成立しない。届いたとしても 4 秒の強制断が先に来る。
    # 単押しを lock / suspend にもしない。headless で lock する画面が無く、suspend は
    # server.nix で止めてあり、寝ても到達できなくなるのは poweroff と同じ。
    # 二度押しで止める仕組みは logind に無く、acpid のハンドラとして自作になる。
    # 上の 2 つの手段で足りるうえ、反応が無いからもう一度押す、で事故が再発する。
    #
    # server.nix (role) に置かないのは、単押しで止まって困るかが、他人が触れる場所に
    # 置いているかで決まるから。role はそこを表していない。
    logind.settings.Login.HandlePowerKey = "ignore";
  };

  # swap はディスクに置かず zram のみ。btrfs 上の swapfile は専用の nodatacow
  # subvolume が要るうえ、プールから容量を固定的に取る。メモリ不足の実害が出たら
  # disk-config.nix に swap subvolume を足す (disko が mkswapfile で作る)。
  zramSwap.enable = true;

  # 2026-11-29 の再起動で、サービスを止め終えた PID 1 がカーネルの RCU Tasks の
  # grace period を約 100 秒待ち、シャットダウンが止まった。足止めしたタスクは
  # 待ちが rcu_task_stall_timeout (既定 10 分) を超えないと名指しされないので、
  # ログからは分からなかった。閾値を 20 秒に下げ、次に起きたら
  # "rcu_tasks detected stalls on tasks:" として出させる。警告が出るだけで挙動は
  # 変わらない。単位は jiffies (この kernel は HZ=1000)。原因が分かったら外す。
  boot.kernelParams = [ "rcupdate.rcu_task_stall_timeout=20000" ];

  # VM イメージ置き場を nodatacow にする。CoW のままだと、大きいファイルへの
  # ランダム in-place 書き込みでエクステントが解放されず実消費が論理サイズを超える。
  #
  # subvolume のマウントオプションではこれができない (disk-config.nix の @vm を見よ)。
  # 属性は空のディレクトリに先に付ける必要があり、既存ファイルには後付けできないので、
  # イメージを置く前に必ず通る tmpfiles でかける。+C は CoW と一緒に圧縮と
  # チェックサムも切るが、VM イメージにはどれも惜しくない。
  systemd.tmpfiles.rules = [
    "h /var/lib/vm - - - - +C"
    # Windows のインストーラは virtio の disk/NIC を認識しないので、ドライバ ISO を
    # 2 台目の CD-ROM として食わせる。pkgs.virtio-win 本体は展開済みのドライバツリー
    # なので、CD-ROM に渡せる ISO はその src のほう。
    # リンクにしておけば、ISO の版が上がってもパスを書き直さなくてよい。
    "L+ /var/lib/vm/virtio-win.iso - - - - ${pkgs.virtio-win.src}"
  ];

  # Windows 11 Pro の VM をここで動かす。ディスクは /var/lib/vm (上の +C) に置く。
  #
  # ゲストを tailnet に入れる前提にしていて、ホスト側で RDP の 3389 を転送していない。
  # ゲストに Tailscale を入れれば固有の tailnet IP が付き、ホストの firewall と
  # NAT hairpin を触らずに Mac の Windows App から届く。DNAT を足すと libvirt の
  # NAT ネットワークと firewall の両方にゲスト固有の設定が生えて、VM を作り直す
  # たびに追随が要る。
  virtualisation.libvirtd = {
    enable = true;
    # ホスト再起動でゲストを managed save しない。保存先は /var/lib/libvirt/qemu/save
    # で @vm の外 = CoW のまま、しかもゲストのメモリ全量が毎回書かれる。
    # Windows は素直に shutdown させ、起動は domain 側の autostart に任せる。
    onShutdown = "shutdown";
    qemu = {
      # Windows 11 のインストーラは TPM 2.0 と UEFI Secure Boot を要求する。
      swtpm.enable = true;
      # OVMF (Secure Boot 対応版を含む) は QEMU に同梱されるようになったので、
      # ovmf の指定は要らない (nixpkgs で submodule ごと削除された)。
    };
  };

  # libvirt の NSS モジュール。ゲストを名前で解決できるようにする (fileSystems が依存)。
  #
  # mkBefore で systemd-resolved (`resolve [!UNAVAIL=return]`) より前に置く。既定の
  # 順序では resolved が「見つからない」と答えた時点で探索が打ち切られ、後ろに
  # 並べても永久に引かれない。
  #
  # 引くのは libvirt の domain 名であって、ゲストが DHCP で申告する hostname では
  # ない。同じ綴りだが解決経路が違う。ゲスト側の名前は Tailscale の MagicDNS も
  # 応答するので、libvirt を前に置いていなければ SMB が tailnet 経由になる。
  # ホストとゲストは NAT (virbr0) で直結しているのだから、そこを通す必然性がない。
  # 逆に言うと、ホスト上では tailnet 名より NAT 側の IP が優先される。
  system.nssModules = [ pkgs.libvirt ];
  system.nssDatabases.hosts = lib.mkBefore [ "libvirt" "libvirt_guest" ];

  # virt-manager (GUI) は入れない。VM の操作は virsh か、別マシンの virt-manager から
  # qemu+ssh://raptorlake/system で繋ぐ。
  users.users.potsbo.extraGroups = [ "libvirtd" ];

  # Google の共有ドライブを Linux から読むための経路。共有ドライブは Drive for
  # Desktop がストリーミング固定で扱う (ミラーできるのはマイドライブだけ) ので、
  # ローカル実体を持てない。ゲストの G: を SMB で出し、ここから読み抜く。
  #
  # ホスト側にコピーを持つ案 (robocopy + スナップショット) は却下した。あれは
  # 「同期が完了するまで待つ」というゲートを作る。実際の運用は「アップロード完了の
  # 連絡を受けたらすぐ処理を始める」なので、待たされるのは処理の前ではなく処理中で
  # ないと困る。読み抜きなら転送は処理に混ざり、古いコピーを掴む余地も無い。
  #
  # 相手は IP ではなく libvirt の domain 名で引く。IP を書くと、それを固定している
  # DHCP 予約 (libvirt 側の状態でリポジトリには入らない) が失われた瞬間に、
  # 気づけない形でマウントが壊れる。domain 名はこちらが付けた名前なので、
  # ゲストの hostname が変わっても影響を受けない。
  #
  # 資格情報はリポジトリに置けないので、root だけが読める /etc/smb-credentials/gdrive
  # (username= と password= の 2 行) を参照する。ホスト再インストール時は手で作る。
  # マウント先は /srv/<VM 名>/<共有名>。橋渡しの VM が増えても同じ形で並ぶ。
  #
  # 共有しているのはゲストのユーザープロファイル 1 つきり。Drive のマウント先を
  # その配下 (~/gdrive/<アカウント>) に置いてあるので、Google アカウントが増えても
  # Windows でフォルダを 1 つ足すだけで、ここは触らなくてよい。
  #
  # ドライブレターを共有していたときは、再起動のたびに共有定義ごと消えた。
  # LanmanServer は起動時に実在しないパスを指す共有を削除するが、Drive の
  # ドライブレターはサインイン後にしか生えないため必ずこれに当たる。
  # 常に実在するフォルダを共有することでこれを回避している。
  #
  # 共有ドライブ名や施設名を共有名に使わないのは、ここが公開リポジトリで、
  # その情報を載せる必然性がないから。
  fileSystems."/srv/raptorlake-win/shimp" = {
    device = "//raptorlake-win/shimp";
    fsType = "cifs";
    options = [
      "credentials=/etc/smb-credentials/gdrive"
      # 書き戻す用途はない。読み取り専用にしておけば、バッチの事故が
      # 共有ドライブに波及しない。
      "ro"
      "uid=1000" "gid=100" "iocharset=utf8" "vers=3.1.1"
      # Drive for Desktop の仮想 FS は一意な inode 番号を返さないので、
      # serverino のままだと readdir が EINVAL で落ちる (ls が Invalid argument)。
      "noserverino"
      # VM が落ちていてもホストの boot を止めない。最初にアクセスした時点で
      # mount し、使わなくなれば外れる。
      "nofail" "x-systemd.automount" "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=30s" "_netdev"
    ];
  };

  # docker の storage-driver は指定していない。btrfs 上では btrfs graph driver が
  # 選ばれることを警戒していたが、common.nix の containerd-snapshotter によって
  # overlayfs snapshotter になることを VM で実測した
  # (`Storage Driver: overlayfs`, `containerd-snapshotter=true`)。
}
