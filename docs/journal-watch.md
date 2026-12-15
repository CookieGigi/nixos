# Journal error watching (xps desktop only)

Every entry the journal logs at priority `err` or worse is either
toasted to the desktop or counted — except a triaged noise list, so the
same five dbus-broker lines per login never make it to the screen. All
of it lives in `modules/home/cookiegigi/programs/journal-watch.nix`
(imported by `programs/default.nix`, so the server home never sees it).

The design mirrors `docs/backup-monitoring.md`: systemd user units +
mako critical toasts as the alert channel (mako is alive whenever the
session is), quickshell reads nothing but a stable query — here there is
no state file at all, the summary is re-derived from the journal on
demand.

## The two halves

| Half | Unit / command | What it does |
|---|---|---|
| Push | `journal-error-watch.service` (systemd user, `default.target`) | `journalctl -f -n 0 -p err -o json` — each new error → `desktop-alert` (shared critical-toast helper, `programs/desktop-alert.nix`), which mako renders and the notification center lists (`app_name` "System", critical → peach border, 30 s expiry — `[urgency=critical]` section in `catppuccin.nix`; bodies truncate at 240 chars with a full-text hint) |
| Pull | `journal-errors` (on PATH, spawned by `services/JournalStatus.qml`) | `journalctl -b -p err -o json` filtered → `{count, last}` JSON for the center's system row; `--raw` prints the filtered log lines for the row's View chip |

The pull side runs only when the notification center opens — no daemon,
no polling. The push side uses `-n 0` so boot-time errors are never
re-toasted at login; the row's count is the authoritative boot summary.

## Noise filter

One ERE alternation (`noise` let-binding) is shared by both halves and
suppresses from *both* toast and count — the journal still records
everything. The patterns are the 2026-12-11 log sweep's triaged set
(`docs/TODO.md` → "log findings"):

- dbus-broker `Ignoring duplicate name` (NixOS package overlap)
- bluetoothd Hands-Free SDP `Host is down` (headset profile quirk)
- bootctl `world accessible` random-seed lines — leaves the list once
  the `/boot` umask fix (TODO) lands
- `NVRM: loading NVIDIA` (driver banner logged at err priority)
- systemd `Failed to adjust io pressure threshold` (tmpfs/cgroup-v2)
- gkr-pam `unable to locate daemon control file` (greetd↔keyring race)
- kernel pci `bridge window … failed to assign`, `Primary bus is hard
  wired to 0` (BIOS resource allocation)
- kernel `ACPI BIOS Error` / `ACPI Error: Aborting method` (Dell
  firmware bug — filters *any* ACPI BIOS error, accepted: the journal
  keeps them)
- xwayland-satellite `Errors from xkbcomp are not fatal`
- ucsi_acpi `UCSI_GET_PDOS failed` / `unknown error` (PD controller
  plug/unplug quirk)
- sudo `: a password is required ;` (this user's own agent preflights)

To triage a new recurring error: add its pattern to `noise`, record the
decision in the TODO log-findings section, rebuild. Warn-level noise
(i2c_hid IRQ, cs35l41 calibration) never reaches `-p err` and needs no
entry.

## Rate limiting (push half)

State in `$XDG_RUNTIME_DIR/journal-watch/` (tmpfs, per boot):

- **Cooldown**: an identical unit+message toasts at most once per
  600 s — a crash-looping service nags at most 6×/hour, not per restart.
- **Burst cap**: at most 10 toasts per rolling 60 s window; the 11th
  becomes a single "Journal error burst" summary toast, the rest stay
  silent. Different-message floods (a broken driver) cannot spam the
  desktop.

Known limits, same class as backup monitoring: toasts are best-effort
(pre-session errors can't reach mako yet — the row still counts them),
and the count is per-boot, not per-day — a reboot clears the slate.

## Test it

```
systemctl --user status journal-error-watch
echo "journal-watch test" | systemd-cat -p err -t journal-watch-test
# → critical toast within a second, +1 on the row next time it opens
journal-errors            # {"count": …, "last": …}
journal-errors --raw     # what the View chip shows
```
