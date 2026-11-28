{...}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ../../modules/desktop
    ../../modules/desktop/networks/wifi-home.nix
    ../../modules/home
    ./tpm.nix
  ];

  networking.hostName = "xps";
  networking.domain = "cookiegigi.com";

  # Persistent journal cap — effective now that /etc/machine-id is persisted;
  # journald's default (10% of /persist ≈ 95G) is far too generous here.
  services.journald.settings.Journal.SystemMaxUse = "2G";

  # Optimus PRIME — Offload Mode
  services.xserver.videoDrivers = ["modesetting" "nvidia"];

  hardware.nvidia = {
    modesetting.enable = true;

    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
