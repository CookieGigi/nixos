{
  lib,
  pkgs,
  ...
}: let
  # Shared critical-toast channel for the alert senders (backup-state,
  # backup-freshness-check, journal-error-watch — docs/backup-monitoring.md,
  # docs/journal-watch.md). One place owns the notify-send boilerplate the
  # senders used to duplicate: user-bus wiring, critical urgency, char-safe
  # body truncation + the full-text hint. Expiry and styling are NOT here —
  # they live in the [urgency=critical] mako section (catppuccin.nix), so
  # toast policy stays receiver-side in one file.
  desktopAlert = pkgs.writeShellScript "desktop-alert" ''
    set -u
    export PATH="${pkgs.coreutils}/bin:${pkgs.jq}/bin:${pkgs.libnotify}/bin"
    # notify-send needs the user bus; timer units may not carry the
    # session environment (XDG_RUNTIME_DIR always is, for user units).
    export DBUS_SESSION_BUS_ADDRESS="''${DBUS_SESSION_BUS_ADDRESS:-unix:path=''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus}"
    if [ $# -lt 2 ]; then
      echo "usage: desktop-alert <app-name> <summary> [body]" >&2
      exit 64
    fi
    app="$1"
    summary="$2"
    body="''${3:-}"
    # Truncate long bodies (journal messages especially) at 240 chars —
    # jq slices by codepoint, head -c would cut mid-glyph — and hint on
    # the toast that the full text lives in the notification center.
    max=240
    if [ "$(printf '%s' "$body" | jq -Rr 'length')" -gt "$max" ]; then
      body="$(printf '%s' "$body" | jq -Rr --argjson n "$max" '.[:$n]') …truncated — full text in the notification center"
    fi
    # Best-effort, like the old inline senders: a missing session must
    # never fail the calling script.
    notify-send -u critical -a "$app" "$summary" "$body" 2>/dev/null || true
    exit 0
  '';
in {
  options.cookiegigi.desktopAlert = lib.mkOption {
    type = lib.types.package;
    default = desktopAlert;
    description = "Shared critical-toast helper (notify-send wrapper) for the backup-monitor and journal-watch alert senders.";
  };
}
