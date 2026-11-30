{pkgs, ...}: {
  # Explicit power policy: power-profiles-daemon (PPD) replaces the implicit
  # TLP enabled by nixos-hardware common/pc/laptop — its
  # `services.tlp.enable = mkDefault (!ppd.enable && !tuned.enable)` makes
  # TLP step aside by itself and satisfies nixpkgs' PPD/TLP assertion.
  #
  # Why PPD over TLP here: `performance` raises the Dell platform_profile
  # (cool/quiet/balanced/performance) on top of CPU EPP — sustained thermal
  # headroom TLP never provides — and gamemode + the quickshell bar can
  # request/display profiles over the standard PPD D-Bus API. TLP's only
  # wins here were its automatic AC/BAT policies (replaced below), USB
  # autosuspend orchestration and audio-codec sleep (kept below); PCIe ASPM
  # was left at default, WiFi power saving comes from the iwlwifi modprobe
  # option in nixos-hardware, and the dGPU RTD3 setup is owned by the nvidia
  # rules — TLP denylisted the nvidia driver anyway.
  services.power-profiles-daemon.enable = true;

  # PPD itself never reacts to power-source changes; this unit preserves
  # TLP's automatic AC/battery behaviour. Gamemode overrides it while a game
  # runs and hands back to it on exit (programs.gamemode.settings.custom).
  systemd.services.power-profile-switch = {
    description = "Set the PPD profile for the current power source";
    after = ["power-profiles-daemon.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig.Type = "oneshot";
    script = ''
      if ${pkgs.gnugrep}/bin/grep -q 1 /sys/class/power_supply/AC/online; then
        ${pkgs.power-profiles-daemon}/bin/powerprofilesctl set balanced
      else
        ${pkgs.power-profiles-daemon}/bin/powerprofilesctl set power-saver
      fi
    '';
  };

  services.udev.extraRules = ''
    ACTION=="change", SUBSYSTEM=="power_supply", ATTR{type}=="Mains", RUN+="${pkgs.systemd}/bin/systemctl --no-block start power-profile-switch.service"
  '';

  # While a game runs: full performance (CPU EPP + Dell thermal profile).
  # On exit: hand back to the profile appropriate for the power source.
  # gamemoded runs as root, so systemctl/powerprofilesctl are both fine.
  programs.gamemode.settings.custom = {
    start = "${pkgs.power-profiles-daemon}/bin/powerprofilesctl set performance";
    end = "${pkgs.systemd}/bin/systemctl --no-block start power-profile-switch.service";
  };

  # Keep TLP's audio-codec power saving. TLP only did this on battery; the
  # static modprobe option also applies on AC, which is negligible.
  boot.extraModprobeConfig = ''
    options snd_hda_intel power_save=1
  '';
}
