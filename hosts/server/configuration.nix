{...}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ./ssh.nix
    ../../modules/server
    ../../modules/home/default-server.nix
  ];

  networking.hostName = "server";
  networking.domain = "cookiegigi.com";

  # trusted-users keeps @wheel on the server: make server-switch runs
  # nixos-rebuild --target-host server which copies the closure as
  # cookegigi@server via nix-copy-closure. The daemon strips
  # --no-check-sigs for untrusted clients, so an unsigned locally-built
  # toplevel would be refused at the copy phase. The xps desktop is
  # root-only (see hosts/xps/configuration.nix) — the threat model
  # differs: untrusted project code runs on the desktop, not here.
  nix.settings.trusted-users = ["root" "@wheel"];

  # Stable machine-id on the ephemeral root — see hosts/xps/configuration.nix
  # for why this must be a kernel param instead of an impermanence bind mount.
  # Fresh ID: the old per-boot IDs only ever left orphaned journal dirs.
  boot.kernelParams = ["systemd.machine_id=96a3a7f54e3880142336671b4e951837"];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
