{pkgs, ...}: let
  # quickshell with Qt 6.12 text-input-v3 bookkeeping warnings dropped:
  # a layer window hiding with a focused text field loses its wl_surface
  # first, so QtWayland keeps the dead surface as "focused" and warns on
  # every later enable. Typing is unaffected. (See niri/config.kdl and
  # greetd/niri-greeter.kdl for the shell launch sites.)
  qs = "${pkgs.quickshell}/bin/qs --log-rules qt.qpa.wayland.textinput.warning=false";

  # Locks only while running on battery; a no-op when plugged into AC.
  # Falls back to locking when no battery status can be read.
  idleLockBattery = pkgs.writeShellScript "idle-lock-battery" ''
    set -uo pipefail

    lock_on_battery() {
      local found=0 status
      for status in /sys/class/power_supply/BAT*/status; do
        [ -r "$status" ] || continue
        found=1
        [ "$(cat "$status")" = "Discharging" ] && return 0
      done
      [ "$found" -eq 0 ]
    }

    if lock_on_battery; then
      exec ${qs} -n -c lockscreen
    fi
  '';

  # Mirror of idleLockBattery for AC power: locks only when a battery
  # status is readable and none reports discharging. A no-op on battery
  # (the 300 s timeout already locked) and when no battery status can be
  # read (a battery-less machine is covered by the battery script's
  # fallback at 300 s).
  idleLockAc = pkgs.writeShellScript "idle-lock-ac" ''
    set -uo pipefail

    lock_on_ac() {
      local found=0 status
      for status in /sys/class/power_supply/BAT*/status; do
        [ -r "$status" ] || continue
        found=1
        [ "$(cat "$status")" = "Discharging" ] && return 1
      done
      [ "$found" -eq 1 ]
    }

    if lock_on_ac; then
      exec ${qs} -n -c lockscreen
    fi
  '';

  # Session niri config with the wallpaper placeholder substituted for a
  # store path (greetd.nix pattern). The repo template keeps the plain
  # "@wallpaper@" string so the niri-validate pre-commit hook
  # (`niri validate --config` on every changed .kdl) still passes on it.
  sessionConfig = pkgs.runCommand "niri-session-config.kdl" {} ''
    cp ${./config.kdl} $out
    substituteInPlace $out \
      --replace-fail '"@wallpaper@"' '"${../../wallpapers/voyager-4.jpg}"'
  '';
in {
  xdg.configFile."niri/config.kdl".source = sessionConfig;

  services = {
    mako.enable = true;
    swayidle = {
      enable = true;
      timeouts = [
        {
          # Monitors off on any power source, before the power-state
          # locks below; niri wakes them on the next input. Absolute
          # path: the swayidle unit's PATH holds only bash.
          timeout = 180;
          command = "${pkgs.niri}/bin/niri msg action power-off-monitors";
        }
        {
          # Battery: lock after 300 s idle.
          timeout = 300;
          command = "${idleLockBattery}";
        }
        {
          # AC: lock after 900 s idle. The battery script no-ops on AC
          # and this one no-ops on battery, so exactly one lock fires
          # per power source.
          timeout = 900;
          command = "${idleLockAc}";
        }
      ];
      events.before-sleep = "${qs} -n -c lockscreen";
    };
  };

  home.packages = with pkgs; [
    # No fonts here: nerd-fonts.jetbrains-mono is installed system-wide
    # (modules/desktop/niri.nix fonts.packages) so the greetd quickshell
    # greeter — running as the greeter user, without this profile — can
    # render Theme.qml's "JetBrainsMono Nerd Font"; user sessions see
    # system fonts via fontconfig.
    # brightnessctl is the session's single declaration: the config.kdl
    # brightness keybinds and quickshell's BrightnessStatus.qml both
    # spawn it by bare name from PATH.
    brightnessctl
    playerctl
    swaybg
    xwayland-satellite
    grim
    slurp
    libnotify

    (pkgs.writeShellScriptBin "screenshot-region" ''
      set -euo pipefail
      DIR="$HOME/Sync/80_PHOTOS/Screenshots"
      mkdir -p "$DIR"
      FILE="$DIR/Screenshot from $(date "+%Y-%m-%d %H-%M-%S").png"
      grim -g "$(slurp)" "$FILE"
      echo -n "$FILE" | wl-copy
      notify-send "Screenshot copied" "Path saved to clipboard: $FILE"
    '')

    (pkgs.writeShellScriptBin "screenshot-full" ''
      set -euo pipefail
      DIR="$HOME/Sync/80_PHOTOS/Screenshots"
      mkdir -p "$DIR"
      FILE="$DIR/Screenshot from $(date "+%Y-%m-%d %H-%M-%S").png"
      grim "$FILE"
      echo -n "$FILE" | wl-copy
      notify-send "Screenshot copied" "Path saved to clipboard: $FILE"
    '')
  ];
}
