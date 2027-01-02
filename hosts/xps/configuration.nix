{...}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ../../modules/desktop
    ../../modules/desktop/networks/wifi-home.nix
    ../../modules/desktop/networks/cencurut-dot-strict.nix
    ../../modules/home
    ../../modules/ai
    ./power.nix
    ./backlight.nix
  ];

  networking.hostName = "xps";
  networking.domain = "cookiegigi.com";

  # trusted-users is a distinct daemon authorization from sudo: trusted
  # users can create unsigned store objects (root-equivalent). Keep it
  # root-only on the desktop so sudo remains the single admin boundary.
  # The server keeps @wheel (see hosts/server/configuration.nix) because
  # make server-switch copies the closure as cookiegigi@server and the
  # daemon refuses unsigned paths from untrusted clients.
  nix.settings.trusted-users = ["root"];

  # Stable machine-id on the ephemeral root. With a tmpfs / and systemd
  # initrd, PID1 establishes the machine ID before any unit — including
  # impermanence's bind mounts — can run, so the ID must come from the
  # kernel command line. An impermanence `files` bind of /etc/machine-id
  # cannot work here: PID1 overmounts /etc/machine-id in early boot
  # (impermanence#229), the helper no-ops on the overmount and fails
  # every live switch. This keeps journald to one stable
  # /var/log/journal/<machine-id>/ dir so its vacuum/caps work again.
  boot.kernelParams = ["systemd.machine_id=a96c400620f248e59e2accfa7652cac7"];

  # Persistent journal cap — effective now that the machine-id is stable;
  # journald's default (10% of /persist ≈ 95G) is far too generous here.
  services.journald.settings.Journal.SystemMaxUse = "2G";

  # Signed Secure Boot chain (security-review TODO item) — Lanzaboote via
  # modules/common/secure-boot.nix. Phase 1: signed systemd-boot + per-generation
  # signed UKIs; keys auto-generate on first boot and auto-enroll through
  # systemd-boot. Live enrollment + verification steps: docs/secure-boot.md.
  # Server stays opted out until its own window (phase 3).
  boot.secureBootChain.enable = true;

  # Compressed RAM swap as the OOM safety net: this host has no disk swap,
  # and local CUDA source builds (ollama-cuda on nixpkgs bumps) can spike
  # tens of GB. Without swap the kernel OOM-killer can livelock the whole
  # box instead of killing a single build — it hard-froze the system twice
  # on 2026-12-13. zram absorbs the spike and keeps the OOM kill surgical.
  zramSwap.enable = true;

  # Optimus PRIME offload. Bus IDs, the offload setup + `nvidia-offload`
  # command and the open kernel module all come from nixos-hardware
  # (dell-xps-15-9530-nvidia); modesetting defaults to true on driver >= 535.
  # Only what nixos-hardware can't provide stays here.
  services.xserver.videoDrivers = ["modesetting" "nvidia"];

  # RTD3: let the dGPU enter D3cold when idle. The fine-grained path needs
  # the open kernel module (nixos-hardware selects it for this RTX 4070);
  # `enable` makes the 595+ driver use kernel suspend notifiers and preserve
  # video memory across s2idle.
  hardware.nvidia.powerManagement = {
    enable = true;
    finegrained = true;
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
