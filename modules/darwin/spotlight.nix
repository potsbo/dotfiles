{ config, lib, pkgs, user, ... }:

let
  home = config.users.users.${user}.home;
  # 2026-12 の avalanche では、索引されていた約 63 万件のうち、Electron アプリ
  # (Notion, Claude, Chrome, Discord) が中身を書き換え続ける Application Support が
  # 33 万件を占めていた。ファイル検索はランチャー (Tinycast) が自前の索引でやるので、
  # Spotlight で引けなくてよい場所はここで外す。
  # ~/Library を丸ごと外さないのは、その下の iCloud Drive (Mobile Documents) と
  # CloudStorage (Google Drive) を検索から落とさないため。
  # ~/.local (worktree 置き場)、~/.cache、~/.claude のようにドットで始まる場所は並べない。
  # Spotlight は最初から見ておらず、書き込んでも mdworker は触りに来ない (fs_usage で確認)。
  excluded = [
    "${home}/Library/Application Support"
    "${home}/Library/Caches"
    "${home}/Library/pnpm"
    "${home}/Library/Python"
    "${home}/src"
  ];
in
{
  # 索引をボリュームごと切る (`mdutil -i off /`) ことはしない。mas が Spotlight の索引
  # (kMDItemAppStoreAdamID) でインストール済みの App Store アプリを探すので、
  # /Applications が索引から消えると masApps をインストール済みと判定できなくなる。
  #
  # 除外 (System Settings > Spotlight > Search Privacy) を書く CLI も nix-darwin の option も
  # 無く、MDM の com.apple.Spotlight は検索結果のカテゴリしか扱えないので、
  # VolumeConfiguration.plist を直接書く。`.metadata_never_index` はボリュームの root に
  # 置いたときしか効かず、フォルダ名に `.noindex` を付けるとパスが変わってしまう。
  # 書いたあとの mds の再起動は `launchctl kickstart` / `stop` だと SIP に拒まれるので
  # killall で落として launchd に上げ直させる。上がった mds が除外を読み、既に索引に
  # 入っていた分も検索から消える (macOS 27.2 で確認)。
  #
  # 足すだけで消さない: Search Privacy に手で足した項目を rebuild で潰さないため。
  # ここから外した場所は除外に残るので、System Settings から消す。
  #
  # この plist は TCC に守られていて、端末に Full Disk Access が無いと root でも読めない。
  # 権限は GUI でしか付けられず新しい Mac では必ず無いので、switch は止めずに飛ばし、
  # 付け忘れは doctor に出す。
  system.activationScripts.postActivation.text = ''
    spotlight_conf=/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist
    if [ -f "$spotlight_conf" ] && ! /usr/bin/head -c 1 "$spotlight_conf" >/dev/null 2>&1; then
      echo "skipping Spotlight exclusions: grant Full Disk Access to this terminal, then rebuild" >&2
    elif [ -f "$spotlight_conf" ]; then
      /usr/bin/plutil -extract Exclusions json -o /dev/null "$spotlight_conf" 2>/dev/null \
        || /usr/bin/plutil -insert Exclusions -array "$spotlight_conf"
      spotlight_changed=
      for spotlight_path in ${lib.escapeShellArgs excluded}; do
        if ! /usr/bin/plutil -extract Exclusions json -o - "$spotlight_conf" \
          | ${pkgs.jq}/bin/jq -e --arg p "$spotlight_path" 'any(.[]; . == $p)' >/dev/null; then
          echo "excluding from Spotlight: $spotlight_path"
          /usr/bin/plutil -insert Exclusions -string "$spotlight_path" -append "$spotlight_conf"
          spotlight_changed=1
        fi
      done
      if [ -n "$spotlight_changed" ]; then
        /usr/bin/killall mds || true
      fi
    fi
  '';
}
