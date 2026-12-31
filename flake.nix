{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mistral-vibe.url = "github:mistralai/mistral-vibe/v3.2.9";

    devenv.url = "github:cachix/devenv/v2.2.2";

    quadlet-nix.url = "github:SEIAROTg/quadlet-nix";

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
      # Pin crane to a rev-URL so lanzaboote gets its OWN lock node: the
      # unpinned github:ipetkov/crane ref would otherwise re-resolve the
      # shared `crane` node that mistral-vibe also uses and silently bump it.
      inputs.crane.url = "github:ipetkov/crane/4686550ff7a79ed02bde8837276354f25a9a88fd";
    };
  };

  outputs = {
    self,
    nixpkgs,
    disko,
    impermanence,
    home-manager,
    nixos-hardware,
    sops-nix,
    git-hooks,
    nixvim,
    quadlet-nix,
    lanzaboote,
    ...
  } @ inputs: {
    checks.x86_64-linux.pre-commit-check = git-hooks.lib.x86_64-linux.run {
      src = ./.;
      hooks = {
        alejandra.enable = true;
        statix.enable = true;
        deadnix = {
          enable = true;
          excludes = ["hardware-configuration"];
        };
        flake-checker.enable = true;
        end-of-file-fixer.enable = true;
        trim-trailing-whitespace.enable = true;
        check-merge-conflicts.enable = true;
        qmlformat = {
          enable = true;
          name = "qmlformat";
          entry = "${nixpkgs.legacyPackages.x86_64-linux.kdePackages.qtdeclarative}/bin/qmlformat --inplace";
          types = ["file"];
          files = "\\.qml$";
        };
        niri-validate = let
          niri = nixpkgs.legacyPackages.x86_64-linux.niri;
        in {
          enable = true;
          name = "niri-validate";
          # niri validate takes exactly one --config file, but pre-commit
          # appends every changed .kdl as a positional argument, so wrap
          # and validate one file at a time.
          entry = "${nixpkgs.legacyPackages.x86_64-linux.writeShellScript "niri-validate-hook" ''
            for file in "$@"; do
              ${nixpkgs.lib.getExe niri} validate --config "$file" || exit 1
            done
          ''}";
          types = ["file"];
          files = "\\.kdl$";
        };
      };
    };

    formatter.x86_64-linux = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      config = self.checks.x86_64-linux.pre-commit-check.config;
      inherit (config) package configFile;
    in
      pkgs.writeShellScriptBin "pre-commit-run" ''
        ${pkgs.lib.getExe package} run --all-files --config ${configFile}
      '';

    nixosConfigurations = {
      xps = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs;};
        modules = [
          ./hosts/xps/configuration.nix
          impermanence.nixosModules.impermanence
          disko.nixosModules.disko
          home-manager.nixosModules.home-manager
          nixos-hardware.nixosModules.dell-xps-15-9530
          nixos-hardware.nixosModules.dell-xps-15-9530-nvidia
          sops-nix.nixosModules.sops
          # Inert until boot.secureBootChain.enable flips (modules/common/secure-boot.nix).
          lanzaboote.nixosModules.lanzaboote
        ];
      };

      server = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit nixvim;};
        modules = [
          ./hosts/server/configuration.nix
          impermanence.nixosModules.impermanence
          disko.nixosModules.disko
          home-manager.nixosModules.home-manager
          nixos-hardware.nixosModules.msi-b550-tomahawk
          nixos-hardware.nixosModules.common-pc-ssd
          sops-nix.nixosModules.sops
          quadlet-nix.nixosModules.quadlet
          # Inert until boot.secureBootChain.enable flips (server rollout,
          # docs/secure-boot.md phase 3); imported now so the option tree exists.
          lanzaboote.nixosModules.lanzaboote
        ];
      };

      xps-iso = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          # 1. iso base
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
          # 2. disko config
          ./hosts/xps/disko.nix
          # 3. disko module (need for disko.nix to work)
          disko.nixosModules.disko
          # 4. overrides (new file!)
          ./modules/iso.nix
        ];
      };

      server-iso = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          # 1. iso base
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
          # 2. disko config
          ./hosts/server/disko.nix
          # 3. disko module (need for disko.nix to work)
          disko.nixosModules.disko
          # 4. overrides (new file!)
          ./modules/iso.nix
        ];
      };
    };

    packages.x86_64-linux = {
      disko = disko.packages.x86_64-linux.disko.override {
        # The pinned Disko package still reads the deprecated stdenv alias.
        stdenv =
          nixpkgs.legacyPackages.x86_64-linux.stdenv
          // {
            inherit (nixpkgs.legacyPackages.x86_64-linux.stdenv.hostPlatform) isDarwin;
          };
      };
    };

    devShells.x86_64-linux.default = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      inherit (self.checks.x86_64-linux.pre-commit-check) shellHook enabledPackages;

      # Project-specific Neovim with qmlls for QML development in this repo
      projectNvim = nixvim.legacyPackages.x86_64-linux.makeNixvim {
        nixpkgs.source = nixpkgs.outPath;
        imports = [
          ./modules/home/cookiegigi/programs/nixvim/default.nix
        ];
        plugins = {
          lsp.servers.qmlls = {
            enable = true;
            package = pkgs.kdePackages.qttools;
          };
          conform-nvim.settings.formatters_by_ft.qml = ["qmlformat"];
        };
      };
    in
      pkgs.mkShell {
        shellHook = ''
          # Guard against global core.hooksPath which breaks pre-commit hook installation.
          # git-hooks.nix only unsets the local config; a global setting still blocks it.
          _global_hooksPath="$(${pkgs.git}/bin/git config --global core.hooksPath 2>/dev/null || true)"
          if [ -n "$_global_hooksPath" ]; then
            echo ""
            echo "WARNING: core.hooksPath is set globally ('$_global_hooksPath')."
            echo "This prevents pre-commit hooks from being installed by the Nix devShell."
            echo "Remove it with: git config --global --unset-all core.hooksPath"
            echo ""
          fi
          unset _global_hooksPath

          ${shellHook}
        '';
        buildInputs =
          enabledPackages
          ++ (with pkgs; [
            git
            sops
            age
            kdePackages.qtdeclarative
            projectNvim
          ]);
      };

    apps.x86_64-linux = {
      bootstrap-authelia = {
        type = "app";
        meta.description = "Bootstrap encrypted Authelia credentials and Immich settings";
        program = let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
          pkgs.lib.getExe (pkgs.writeShellApplication {
            name = "bootstrap-authelia";
            runtimeInputs = with pkgs; [
              sops
              authelia
              openssl
              jq
              coreutils
              (python3.withPackages (ps: [ps.argon2-cffi]))
            ];
            text = builtins.readFile ./scripts/bootstrap-authelia.sh;
          });
      };

      rotate-authelia-password = {
        type = "app";
        meta.description = "Rotate an Authelia user password hash in encrypted secrets";
        program = let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
          pkgs.lib.getExe (pkgs.writeShellApplication {
            name = "rotate-authelia-password";
            runtimeInputs = with pkgs; [
              sops
              jq
              coreutils
              (python3.withPackages (ps: [ps.argon2-cffi]))
            ];
            text = builtins.readFile ./scripts/rotate-authelia-password.sh;
          });
      };

      bootstrap-zot = {
        type = "app";
        meta.description = "Bootstrap encrypted Zot publisher credentials";
        program = let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
          pkgs.lib.getExe (pkgs.writeShellApplication {
            name = "bootstrap-zot";
            runtimeInputs = with pkgs; [sops apacheHttpd jq coreutils];
            text = builtins.readFile ./scripts/bootstrap-zot.sh;
          });
      };

      bootstrap-zot-oidc = {
        type = "app";
        meta.description = "Bootstrap or rotate encrypted Zot OIDC client credentials";
        program = let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
          pkgs.lib.getExe (pkgs.writeShellApplication {
            name = "bootstrap-zot-oidc";
            runtimeInputs = with pkgs; [sops authelia jq coreutils];
            text = builtins.readFile ./scripts/bootstrap-zot-oidc.sh;
          });
      };

      edit-secrets = {
        type = "app";
        meta.description = "Edit SOPS-encrypted secrets using the configured age key";
        program = let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
          toString (
            pkgs.writeShellScript "sops-edit-secrets" ''
              export SOPS_AGE_KEY_FILE="''${SOPS_AGE_KEY_FILE:-/persist/var/lib/sops-nix/key.txt}"
              exec ${pkgs.sops}/bin/sops "''${1:-secrets/secrets.yaml}"
            ''
          );
      };
    };
  };
}
