{
  config,
  pkgs,
  ...
}: let
  # Known-noise filter — the 2026-12-11 log sweep's triaged set
  # (docs/TODO.md → "log findings"): recurring, verified-harmless boot
  # chatter. One source of truth for both halves below (push toasts and
  # the pull summary); the journal itself still records everything.
  # ERE alternation matched against MESSAGE. The bootctl random-seed
  # "world accessible" lines left this list with the disko ESP umask=0077
  # fix (2026-12-15) — if they ever reappear, that is a regression worth
  # a toast; the sudo line is this user's own `sudo true` agent preflights.
  noise = "Ignoring duplicate name|Hands-Free Voice gateway SDP record|NVRM: loading NVIDIA|Failed to adjust io pressure threshold|unable to locate daemon control file|bridge window.*failed to assign|Primary bus is hard wired to 0|ACPI BIOS Error|ACPI Error: Aborting method|Errors from xkbcomp are not fatal|ucsi_acpi.*(UCSI_GET_PDOS failed|unknown error)|: a password is required ;";

  # Both scripts run from systemd user units / the session; keep their
  # PATH self-contained (journalctl is not in a unit's default PATH).
  scriptPath = "${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.systemd}/bin:${pkgs.jq}/bin";

  # Shared critical-toast channel (programs/desktop-alert.nix): user-bus
  # wiring, critical urgency, char-safe body truncation + the full-text
  # hint live there; expiry + styling are mako-side ([urgency=critical],
  # catppuccin.nix).
  alert = config.cookiegigi.desktopAlert;

  # Pull half: the current boot's error summary for the notification
  # center's system row (services/JournalStatus.qml — MailStatus-style
  # on-demand query, no daemon). `--raw` prints the filtered log lines
  # for the row's View chip (journalctl --grep cannot invert).
  journalErrors = pkgs.writeShellScriptBin "journal-errors" ''
    export PATH="${scriptPath}"
    noise="${noise}"
    if [ "''${1:-}" = "--raw" ]; then
      journalctl -b -p err -o json --no-pager \
        | jq -r --arg n "$noise" 'select((.MESSAGE|tostring) | test($n) | not)
            | "\((._SOURCE_REALTIME_TIMESTAMP // .__REALTIME_TIMESTAMP // 0 | tonumber) / 1000000 | todate) \(._SYSTEMD_UNIT // .SYSLOG_IDENTIFIER // ._COMM // "?"): \(.MESSAGE|tostring)"'
      exit 0
    fi
    journalctl -b -p err -o json --no-pager \
      | jq -s --arg n "$noise" 'map(select((.MESSAGE|tostring) | test($n) | not))
          | {count: length,
             last: (if length == 0 then null else
               {unit: (.[-1]._SYSTEMD_UNIT // .[-1].SYSLOG_IDENTIFIER // .[-1]._COMM // "?"),
                message: ((.[-1].MESSAGE|tostring)[0:200])} end)}'
  '';

  # Push half: follow the journal and toast each new error through mako
  # (critical urgency → lands as a card in the notification center).
  # State lives in XDG_RUNTIME_DIR (tmpfs, per-boot): no persistence
  # needed — the summary row re-derives the count from the journal.
  watchScript = pkgs.writeShellScript "journal-error-watch" ''
    set -u
    export PATH="${scriptPath}"
    noise="${noise}"
    state="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/journal-watch"
    cooldown=600 # identical unit+message re-toasts at most every 10 min
    burst_max=10  # toasts per rolling 60 s window before suppression
    mkdir -p "$state/seen"
    # -n 0: never replay old entries — the summary row counts the boot
    # backlog; this unit only pushes errors as they happen.
    journalctl -f -n 0 -p err -o json --no-pager | while read -r line; do
      msg=$(jq -r '.MESSAGE|tostring' <<<"$line" 2>/dev/null) || continue
      printf '%s' "$msg" | grep -qE "$noise" && continue
      unit=$(jq -r '._SYSTEMD_UNIT // .SYSLOG_IDENTIFIER // ._COMM // "?"' <<<"$line" 2>/dev/null)
      now=$(date +%s)
      key=$(printf '%s' "$unit $msg" | sha256sum | cut -c1-24)
      seen="$state/seen/$key"
      if [ -f "$seen" ] && [ "$((now - $(cat "$seen" 2>/dev/null || echo "$now")))" -lt "$cooldown" ]; then
        continue
      fi
      echo "$now" > "$seen"
      # Burst cap: past burst_max toasts in a minute the (burst_max+1)-th
      # becomes one summary toast and the rest stay silent — a broken
      # driver spamming the log must not spam the desktop.
      ws=0
      bc=0
      [ -f "$state/burst" ] && read -r ws bc < "$state/burst" || true
      if [ "$((now - ws))" -ge 60 ]; then ws="$now"; bc=0; fi
      bc=$((bc + 1))
      printf '%s %s\n' "$ws" "$bc" > "$state/burst"
      if [ "$bc" -gt "$burst_max" ]; then
        if [ "$bc" -eq $((burst_max + 1)) ]; then
          "${alert}" "System" "Journal error burst" \
            "More than $burst_max errors in the last minute — further toasts suppressed. See: journalctl -b -p err"
        fi
        continue
      fi
      # Full message: desktop-alert owns truncation (+ the full-text
      # hint) so long journal bodies don't blow up the toast.
      "${alert}" "System" \
        "System error: $(printf '%s' "$unit" | head -c 80)" \
        "$msg"
    done
  '';
in {
  home.packages = [journalErrors];

  systemd.user.services.journal-error-watch = {
    Unit = {
      Description = "Journal error watcher → mako critical toasts (docs/journal-watch.md)";
    };
    Service = {
      ExecStart = "${watchScript}";
      Restart = "on-failure";
      RestartSec = "10s";
    };
    Install.WantedBy = ["default.target"];
  };
}
