# Backup monitoring (laptop-local, systemd-native)

The backup jobs are systemd **user** units (`restic-backup`,
`mail-backup` in `programs/backup.nix`), so they only run inside a
logged-in session — which means mako is alive whenever a backup can fail.
Desktop notifications are therefore the right alert channel: delivery
needs no always-on watcher (the server is only powered on for backups),
and the repeating freshness nag self-heals a missed toast. The quickshell
indicator (the backup section of the monitoring dashboard popup's Local
tab — `programs/quickshell/popups/MonitoringPopup.qml` via the read-only
`services/BackupStatus.qml`) only *reads* the state described here; no
monitoring logic lives in the widget.

## State store

`~/.local/state/backup-monitor/`, persisted via `persistence.nix` —
without that bind every reboot would look like "never backed up".

| File | Writer | Contents |
|---|---|---|
| `restic.json` | `resticScript` only | status, timing, counters |
| `mail.json` | mail backup script only | same schema |
| `freshness.json` | freshness check only | `alerting`, `last_alert_ts` |
| `events.log` | all (append-only) | one line per event |

Per-job schema (`backup-state` helper, atomic tmp+`mv` writes — a reader
never sees partial JSON):

```json
{
  "status": "running | ok | warn | fail | waiting",
  "started_at": null, "finished_at": null, "duration_s": null,
  "last_success_ts": null,
  "consecutive_failures": 0,
  "last_error": null
}
```

- `ok` — run completed. `warn` — mail only: the tars were written, the
  IMAP pull failed (last-known-good archived); counts as a success.
- `fail` — the unit exited non-zero. Increments `consecutive_failures`;
  `last_error` carries the failing phase.
- `waiting` — preflight exit 75 (server off / away from home). Never a
  failure, never counted; the state flips back on the next attempt.
- `running` — written at script start; a kill (e.g. the 24 h
  `TimeoutStartSec`) bypasses the EXIT trap and leaves it behind — the
  freshness check flags it after 26 h and the next start resets it.

`events.log` lines: `<iso8601> <job> <status> <detail>`. `ok`/`warn`
are always logged; `fail`/`waiting` only on transition, so the hourly
away-retry loop or a night of failed retries adds one line, not 24. The
journal keeps every attempt in full.

## Alerts

All toasts go through the shared `desktop-alert` helper
(`programs/desktop-alert.nix`: user-bus wiring, critical urgency,
240-char truncation + full-text hint). Mako renders critical urgency with
the `[urgency=critical]` section (`catppuccin.nix`): peach border on
mantle — the center's critical-card convention — and a 30 s expiry (no
persist-to-dismiss; the notification center keeps expired toasts as
history).

- **Failing**: critical mako toast on the transition into **3
  consecutive** failures (`desktop-alert Backup`). With the
  restic unit's hourly retry that means "~3 h persistently failing";
  one-off failures self-heal silently but stay visible in the state
  files and events.
- **Stale**: `backup-freshness-check.timer` (daily 12:00, `Persistent`)
  toasts when a job's `last_success_ts` is older than **61 days**, when
  no state exists yet ("first run pending?"), or for a zombie `running`
  state (> 26 h). Re-nags weekly (`freshness.json`), records recovery as
  a `fresh ok` event.

Known limits: toasts are best-effort (session down or rebooted before
you look → lost toast; the weekly re-nag and the journal cover it), and
a powered-off laptop can never report anything — only an external
heartbeat (hosted healthchecks.io, not implemented) catches that case.

## Knobs

All in `modules/home/cookiegigi/programs/backup.nix`:

| Knob | Where | Value |
|---|---|---|
| Stale threshold | freshness script | `61 * 86400` |
| Failure toast threshold | `backup-state` finish | `3` |
| Zombie-run threshold | freshness script | `26 * 3600` |
| Re-nag interval | freshness script | `7 * 86400` |
| Check time | timer | `12:00` daily |

## Test recipes

```bash
state=~/.local/state/backup-monitor

# watch a live run flip status
systemctl --user start restic-backup.service
watch -n5 jq .status "$state/restic.json"

# a real failure path, without touching anything:
# stop the server's restic container, or run the script with a wrong
# RESTIC_REST_PASSWORD in the environment — preflight passes (port up),
# snapshots/init fails, unit fails, state records fail + die() message.

# forge a stale stamp → toast fires on the next check
tmp=$(mktemp); jq --argjson now "$(date +%s)" \
  '.last_success_ts = $now - 90*86400' "$state/restic.json" > "$tmp" \
  && mv "$tmp" "$state/restic.json"
systemctl --user start backup-freshness-check.service
```

## History semantics

The journal (stable machine-id, 2 GiB cap) is the full-fidelity log;
`events.log` is the compact human-readable timeline; the restic repos
themselves are the authoritative *success* history — `restic snapshots`
survives even the laptop.
