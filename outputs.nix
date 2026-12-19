{
  self,
  nixpkgs,
  home-manager,
  sops-nix,
  disko,
  ...
}@inputs: let
  lib = nixpkgs.lib;

  sUsers = [ "anscor" ];

  # AI 专用身份：按主机指定，默认没有。
  # 只有跑 AI 工具的主机通过 specialArgs 打开（见 hosts/aiagent/default.nix），
  # 避免 tencent / wsl 上凭空多出一个用户。
  aiUsers = [ ];

  getCommonModules = system: [
    ./nix-settings.nix
    ./users.nix
    ./sops
    
    ./modules/core

    ./modules/cli/security
    # ./modules/cli/shell
    # ./modules/cli/system/monitor.nix

    sops-nix.nixosModules.sops
  ] ++ lib.attrValues disko.nixosModules ++ [
    home-manager.nixosModules.home-manager

    ./modules/home-manager
    ./modules/home-manager/users.nix
  ];

  mkSystem = builder: {
    system,
    modules ? [],
    specialArgs ? {},
    moduleNames ? [],
    ...
  }@attrs:
  builder {
    inherit system;
    specialArgs = { inherit inputs sUsers aiUsers paseoPackage; } // specialArgs;
    modules =
      (getCommonModules system)
      ++ modules
      ++ lib.map (name: ./modules/${name}) moduleNames;
  } // (removeAttrs attrs [ "system" "modules" "specialArgs" "moduleNames" ]);

  mkNixos = path: mkSystem nixpkgs.lib.nixosSystem ({ system = "x86_64-linux"; } // import path);

  # 单一定义，同时供 packages.paseo（CI 构建）与 services.paseo.package（目标机运行）
  # 使用。两处必须是同一个 derivation，否则目标机不会命中 CI 推入的缓存。
  #
  # 关于 npmDepsHash：
  # v0.9.2 / v0.11.1 / v0.12.0 的 tag 自带的 nix/npm-deps.hash 都是过期的（上游 CI
  # 只监听 main，修正提交进不了 tag），因此一直显式 override。v0.22.0 的 tag 自带值
  # 恰好是正确的：与上游修正提交 66f9a18「chore(release): reconcile 0.22.0」的值一致，
  # 且该提交与 v0.22.0 tag 的 package-lock.json blob sha 同为 e17258db。
  # 下面仍按以往版本的做法显式写死该值（与 tag 自带的 nix/npm-deps.hash 相同）：
  #   sha256-TP0dxMJRO4kQGGS3ky/aKb9EgyWihl100TJr0h5Fcj4=
  paseoPackage = inputs.paseo.packages."x86_64-linux".default.override {
    npmDepsHash = "sha256-TP0dxMJRO4kQGGS3ky/aKb9EgyWihl100TJr0h5Fcj4=";
  };
in {
  # 供 CI 构建（.#paseo）。
  packages = {
    "x86_64-linux" = {
      paseo = paseoPackage;
    };
  };

  nixosConfigurations."tencent"   = mkNixos ./hosts/tencent;
  nixosConfigurations."aiagent"   = mkNixos ./hosts/aiagent;
  nixosConfigurations."wsl"       = mkNixos ./hosts/wsl;
}