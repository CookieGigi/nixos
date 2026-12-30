{pkgs, ...}: {
  # Bootloader.
  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 10;
      };
      # Boot the default generation immediately instead of waiting 5 s at
      # the menu. Hold a key during early boot (or `bootctl set-timeout`)
      # to still get the generation menu for rollbacks.
      timeout = 0;
      efi.canTouchEfiVariables = true;
    };
    kernelPackages = pkgs.linuxPackages_latest;
  };

  # Nix settings
  nix = {
    gc = {
      automatic = true;
      options = "--delete-older-than 30d";
    };
    settings = {
      auto-optimise-store = true;
      experimental-features = ["nix-command" "flakes"];
      # Cap intra-derivation parallelism. CUDA source builds (ollama-cuda,
      # which never lands on cache.nixos.org) spawn one `cicc` device
      # compiler per parallel job; with the default (all 20 threads) the
      # 2026-12-13 flake bump exhausted all 32G of RAM and hard-froze the
      # machine twice mid-`nixos-rebuild` (no swap, journald starved).
      cores = 4;
      # Emergency brake against a full store filesystem: during builds, when
      # free space drops below min-free Nix garbage-collects all unreachable
      # paths and then continues, so an unattended rebuild survives a filling
      # disk instead of dying with ENOSPC (rooted paths — live generations,
      # running services — are never touched). max-free is deliberately left
      # at the nix 2.35 default (infinity = free everything dead); older nix
      # defaulted it to 1G, which would silently disable this trigger —
      # re-check on major nix bumps. /nix shares the BTRFS pool with /persist
      # (and /data on the server), so this brakes on any subvolume's growth.
      min-free = "10G";
      # trusted-users is a distinct daemon authorization from sudo: trusted
      # users can create unsigned store objects (root-equivalent). Keep it
      # root-only so sudo remains the single admin boundary. Verified that
      # devenv, nix flake check, and nixos-rebuild build all work without
      # @wheel trust (2026-12-30, branch vibe/trusted-users-root).
      trusted-users = ["root"];
      # The pinned devenv input (github:cachix/devenv) builds against cachix's
      # own nixpkgs fork (github:cachix/devenv-nixpkgs) and bundles the cachix
      # CLI, so part of its closure never lands on cache.nixos.org and would
      # rebuild from source on any cache miss. List options merge with the
      # NixOS defaults, so cache.nixos.org stays first without re-listing it.
      substituters = [
        "https://devenv.cachix.org"
        "https://cachix.cachix.org"
        # CUDA-enabled packages (ollama-cuda, torch, …) are unfree, so Hydra
        # never builds them and cache.nixos.org never has them. This is the
        # nixpkgs CUDA maintainers' community cache (successor of
        # cuda-maintainers.cachix.org since Nov 2025). Hits depend on their
        # build set matching our pinned nixpkgs rev — misses just build
        # locally, so it costs nothing to try.
        "https://cache.nixos-cuda.org"
      ];
      trusted-public-keys = [
        "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
        "cachix.cachix.org-1:eWNHQldwUO7G2VkjpnjDbWwy4KQ/HNxht7H4SSoMckM="
        "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      ];
    };
  };

  # Allow proprietary Nvidia drivers
  nixpkgs.config.allowUnfree = true;

  # Impermanence base mount
  fileSystems."/persist".neededForBoot = true;

  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      "/etc/ssh"
      "/var/log"
      "/var/lib/nixos"
      "/var/lib/systemd/coredump"
    ];
  };
}
