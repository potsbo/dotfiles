{ buildGoModule, fetchFromGitHub }:

let
  # renovate: datasource=github-releases depName=aquaproj/aqua
  version = "2.66.1";
in
# nixpkgs にも aqua はあるが使わない。standard registry の ref は Renovate が毎日上げて
# automerge するが、registry の更新が古い aqua を全部落としたことがある
# (https://github.com/aquaproj/aqua-registry/issues/3829)。nixpkgs の aqua は 2.62.2 から
# 2.66.1 まで 3 か月半上がらなかった (2026-07〜11) ので、本体も Renovate で同じ速さで追う。
#
# go は固定しない。go_1_XX で override すると nixpkgs の default が進んでも追従せず、
# Renovate も attr 名は書き換えないので手で bump することになる (2026-09 に一度やった)。
# aqua の go.mod が nixpkgs の default より新しい go を要求したときだけ一時的に
# override し、default が追いついたら外す。
buildGoModule {
  pname = "aqua";
  inherit version;

  src = fetchFromGitHub {
    owner = "aquaproj";
    repo = "aqua";
    rev = "v${version}";
    hash = "sha256-IrJb2TIKgcSffQ4IKmivDEeG2+YJkQN6B1j7+EEKaDk=";
  };

  vendorHash = "sha256-xgFQ2iVUbSRupTdCOBe258D5t7kXVP0xEwkuvm+HRgY=";

  # 公式 release (goreleaser) と同じく main.version を埋める。無いと `aqua version` が
  # unknown になり、aqua 自身の update 判定やログの version 表示も効かない。
  # release は main.commit / main.date / main.builtBy も渡すが、main.go に受ける変数が
  # 無く no-op なので付けない。
  ldflags = [ "-s" "-w" "-X main.version=${version}" ];

  # テスト実行をスキップする。
  # aqua のテストが /bin/date をハードコードしており、nix サンドボックスには存在しないため失敗する。
  # aqua 本体の品質は upstream CI で担保されているため、ここでのテストは不要。
  doCheck = false;
}
