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
      trusted-users = ["root" "@wheel"];
      # The pinned devenv input (github:cachix/devenv) builds against cachix's
      # own nixpkgs fork (github:cachix/devenv-nixpkgs) and bundles the cachix
      # CLI, so part of its closure never lands on cache.nixos.org and would
      # rebuild from source on any cache miss. List options merge with the
      # NixOS defaults, so cache.nixos.org stays first without re-listing it.
      substituters = [
        "https://devenv.cachix.org"
        "https://cachix.cachix.org"
      ];
      trusted-public-keys = [
        "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
        "cachix.cachix.org-1:eWNHQldwUO7G2VkjpnjDbWwy4KQ/HNxht7H4SSoMckM="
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
