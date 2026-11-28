{pkgs, ...}: {
  # Bootloader.
  boot = {
    loader.systemd-boot = {
      enable = true;
      configurationLimit = 10;
    };
    loader.efi.canTouchEfiVariables = true;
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
    };
  };

  # Allow proprietary Nvidia drivers
  nixpkgs.config.allowUnfree = true;

  # Impermanence base mount
  fileSystems."/persist".neededForBoot = true;

  environment.persistence."/persist" = {
    hideMounts = true;
    files = [
      # Stable machine-id so journald keeps one journal dir across
      # reboots instead of one per boot (its vacuum only tracks the
      # current machine-id, so orphaned dirs were never cleaned).
      "/etc/machine-id"
    ];
    directories = [
      "/etc/ssh"
      "/var/log"
      "/var/lib/nixos"
      "/var/lib/systemd/coredump"
    ];
  };
}
