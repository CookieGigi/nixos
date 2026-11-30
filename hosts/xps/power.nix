{pkgs, ...}: let
  # Pick the PPD profile for the current power source. Shared by the
  # switcher unit and gamemode's end hook: gamemode.ini cannot hold
  # shell syntax — its ini parser truncates values at `;`, so an inline
  # `if …; then …` became an incomplete `if` that failed with a syntax
  # error. The hook must be a single script path.
  profileForSource = pkgs.writeShellScript "ppd-profile-for-power-source" ''
    if ${pkgs.gnugrep}/bin/grep -q 1 /sys/class/power_supply/AC/online; then
      ${pkgs.power-profiles-daemon}/bin/powerprofilesctl set balanced
    else
      ${pkgs.power-profiles-daemon}/bin/powerprofilesctl set power-saver
    fi
  '';
in {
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
  # TLP's automatic AC/battery behaviour at boot and on udev AC events
  # (gamemode restores profiles on its own, see below). No After= on
  # power-profiles-daemon.service: PPD's shipped unit has
  # After=multi-user.target, and NixOS orders wanted-by units before their
  # target — the extra After= forms an ordering cycle that blocks both
  # units at switch/boot. powerprofilesctl D-Bus-activates PPD on demand,
  # so no ordering is needed anyway.
  systemd.services.power-profile-switch = {
    description = "Set the PPD profile for the current power source";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${profileForSource}";
    };
  };

  services.udev.extraRules = ''
    ACTION=="change", SUBSYSTEM=="power_supply", ATTR{type}=="Mains", RUN+="${pkgs.systemd}/bin/systemctl --no-block start power-profile-switch.service"
  '';

  # While a game runs: full performance (CPU EPP + Dell thermal profile).
  # On exit: restore the profile appropriate for the current power source.
  # gamemoded runs unprivileged (polkit denies it systemctl), but PPD's
  # D-Bus policy lets anyone set profiles, so both hooks are plain
  # powerprofilesctl / script invocations.
  programs.gamemode.settings.custom = {
    start = "${pkgs.power-profiles-daemon}/bin/powerprofilesctl set performance";
    end = "${profileForSource}";
  };

  # Keep TLP's audio-codec power saving. TLP only did this on battery; the
  # static modprobe option also applies on AC, which is negligible.
  boot.extraModprobeConfig = ''
    options snd_hda_intel power_save=1
  '';
}
