# Restic 3-2-1 backup — server

Weekly (Sat 06:00, `server-restic-backup.timer`, `Persistent` — a powered-off
server catches up on boot) restic snapshots of `/persist` — the app state the
containers own — into **two encrypted repos**, giving three copies on two
media with one offsite. The system-level twin of the xps job
([restic-backup.md](restic-backup.md)): `/persist` app data is owned by the
service users, so this runs as root, not as a home-manager unit.

| Copy | Location | Medium |
|------|----------|--------|
| 1 | the live tree on the NVMe (`/persist`) | — |
| 2 | `/backup/server-restic` | on-site HDD (cold tier behind `medialuks`) — survives NVMe death |
| 3 | `rclone:FILEN:90_BACKUPS/server-restic` on the Filen drive (2.5 TiB plan) | offsite cloud |

Copy 3 rides `restic copy` from the local repo — the job never re-reads the
tree for the cloud copy, only missing blobs go over the uplink. The cloud repo
is reached through rclone's **native `filen` backend** — no local proxy since
2027-01-02 (branch `vibe/webdav-proxy-elimination`, same change as the xps
job): the backend talks straight to the Filen API, authenticating with the
email + password + apiKey fields of the sops `filen-auth-config` blob
(`secrets/filen.yaml` — the same blob `filen-sync.service` uses for the
daemon). No loopback listener, no port, no credentials in argv. The old route
(`filen-webdav-proxy.service` on port 1902 + rclone's webdav backend with
proxy-specific sops credentials) was retired with it; the unit is gone and
the script no longer starts/stops anything around the cloud phase.
`90_BACKUPS/` is sync-ignored, so repo files never land in `~/Sync`.

## Related xps LAN retention (2026-12-31)

`modules/server/restic-backup.nix` also defines the root-side
`xps-restic-maintenance.service` / `.timer` for the **xps** LAN repo at
`/backup/xps-restic/xps` (Sun 06:30, weekly 8 / monthly 12 / yearly 3, hourly
retry). rest-server's data directory is the parent `/backup/xps-restic`; its
REST URL `/xps` selects the nested repository. The xps REST endpoint is
append-only, so this direct local job is the only automated LAN
`forget/prune` path. It has separate monitor state,
`backup-xps-restic-maintenance.prom`, boot emit, and a 9-day Grafana stale
alert; it does not change the server backup set or schedule below. The job
runs as `root:restic` with umask `0007`, matching rest-server's
group-accessible repo modes so the REST user can read root-created files;
`users.users.restic.homeMode = "0770"` preserves that access across switches,
and the repo password remains root-only. The one-time post-switch mode
migration is complete: parent/repo/config are `restic:restic`
`0770`/`0770`/`0660`, and the 4 root-created data/index files from the first
maintenance run are `root:restic` `0440`. That run removed only superseded
LAN snapshot `692a4b38` in 6 s with monitor ok/cf 0; the follow-up REST
backup/restore and no-cache LAN/cloud SHA-256 drills passed. The shared xps
repo password is deployed to server root for this job, so server root can
decrypt the xps LAN and cloud repos. Full trust and live evidence:
[restic-backup.md](restic-backup.md).

## What is in the set — and why /media is not

The 2026-12-13 dedup audit (sha256, both sides) settled the deferred TODO
prerequisite: `/media` is **100 % covered by the Filen drive** — 81.22 GiB
byte-identical to the JD tree, and the 39.8 GiB album zip
(`Download 2026-07-31…zip`) 99.92 % identical; the stragglers were migrated
into the tree and the zip deleted. `/media` already has three copies (cloud +
both local mirrors), so it is not backed up here. The 2026-12-17 retirement
went further: the library trees left `/media` entirely (only the
re-downloadable `/media/ai` weights remain), and paperless's originals moved
into `/persist/paperless/media` — they now ride this job as ordinary app
state (+~1.3 GiB logical with the whole-drive ingest corpus and its OCR
archive versions).

The backup set is `/persist` minus the excludes
(`restic-excludes-server` in [restic-backup.nix](../modules/server/restic-backup.nix)):

| Exclude | Reason |
|---------|--------|
| `home/cookiegigi/Sync` | the drive's mirror — three copies exist already, and its *versioned* copy rides the xps job, whose LAN repo physically lives on this very HDD ([restic-backup.md](restic-backup.md)); server set stays lean (decision 2026-12-13) |
| `var/lib/llama-cpp`, `speaches/cache`, `immich/model-cache` | re-downloadable model weights |
| `jellyfin/cache` | regenerable transcode/artwork cache |
| `paperless/consume` | transient drive-ingest staging — the drive keeps every source file, and paperless moves what it ingests into its media tree |
| `tmp` | scratch space (any path segment named `tmp`) |

~123 GiB logical source (~1.17M files — the immich state dominates; the
first full run stored 66.649 GiB compressed into each repo, so ~67 GiB on
the HDD and ~67 GiB in the cloud per full set, weeklies are a few MiB):
immich (library + postgres; the model cache is excluded), paperless,
minecraft, jellyfin config, bookorbit, the small service dirs,
plus the sops age key (`/persist/var/lib/sops-nix` — the trust root, inside
the backup by design; the repo password in Bitwarden is what makes this
recoverable) and the filen daemon state (`~/.config/filen-cli` — the sync
DB, so a restore does not force a full re-population of the mirror).

> Sizing pitfall, found live: measuring the set with `du` as an unprivileged
> user silently skips the service-owned 700 dirs (postgres, minecraft,
> paperless…) and undersells it as ~21 GiB. `du` also reports BTRFS
> *compressed* usage while restic counts logical bytes. restic's own
> "processed X files, Y GiB" summary is the ground truth.

Live databases (immich/postgres, prometheus) are snapshotted crash-consistent —
the same guarantee a power cut gives; postgres recovers via WAL replay on
restore. A `pg_dump` pre-step is a possible refinement, not wired yet.

## Secrets

| Key | File | Used by | Notes |
|-----|------|---------|-------|
| `restic-repo-password` | `secrets/backup.yaml` (shared with xps) | root: `xps-restic-maintenance` only | xps trust domain, not the server repo password above; server root can decrypt both xps repos as of 2026-12-31 |
| `server-restic-repo-password` | `secrets/server-restic.yaml` (sops, both age recipients) | root: `RESTIC_PASSWORD_FILE` | **the only key to both server repos** — save a Bitwarden copy (`bwu`, new item). Retrieve: `sudo SOPS_AGE_KEY_FILE=/persist/var/lib/sops-nix/key.txt sops -d secrets/server-restic.yaml` (the age key is root-only — a bare `sops -d` in a user shell has no key and fails with "Failed to get the data key", the server itself decrypts fine). Separate trust domain from the xps `restic-repo-password` |
| `filen-auth-config` | `secrets/filen.yaml` | root backup script (cloud phase rclone env) + `filen-sync.service` daemon | the Filen CLI auth config blob; the script extracts email/password/apiKey for the native backend. The old `filen-webdav-user`/`filen-webdav-pass` entries still sit encrypted in `secrets/backup.yaml` (root-only age key) but are no longer declared — harmless |

## Retention

- Local repo: `forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune` every run.
- Cloud repo: same `forget` (no weekly prune — WebDAV prune rewrites packs),
  then on the first run of each month: `prune` + `check` on the cloud repo
  and `check` on the local repo.

## Monitoring

Same contract as [backup-monitoring.md](backup-monitoring.md), minus the toast
surface (headless): `backup-state` (in the module) writes
`/persist/backups/backup-monitor/server-restic.json` (single writer, atomic
tmp+mv) and appends transition-only lines to `events.log`; the journal holds
full fidelity. Every state change also rewrites
`/run/node-exporter/backup.prom` — gauges `homelab_backup_last_success_timestamp_seconds`,
`homelab_backup_consecutive_failures`, `homelab_backup_running`,
`homelab_backup_last_duration_seconds` — scraped by the node-exporter
textfile collector (30 s, [monitoring.nix](../modules/server/monitoring.nix)),
so the metrics are the freshness check.

`/run` is tmpfs, so `backup-metrics-emit.service` re-emits `backup.prom` from
the persisted JSON once per boot (`wantedBy` multi-user, ordered after the
`/persist` mount). The emit is also the one reconciliation point: a persisted
`running` with no live run — the box died mid-run, a systemd kill bypasses
the script's EXIT trap — is recorded as `fail "interrupted by reboot"`
(failures+1, events.log) instead of mirroring a phantom
`homelab_backup_running 1` for a week; a genuinely in-flight run (Persistent
timer catch-up at boot) is never falsely failed.

Grafana wires the freshness check as the `backup_stale` alert
([monitoring-grafana.nix](../modules/server/monitoring-grafana.nix)): the
last success older than **9 days** (weekly cadence — one missed Saturday plus
retry grace). The contract is readable today:

```bash
ssh server cat /persist/backups/backup-monitor/server-restic.json
curl -s localhost:9100/metrics | grep homelab_backup
```

## Operations

```bash
systemctl list-timers server-restic-backup*         # next elapse
sudo systemctl start server-restic-backup.service   # manual run (root: /persist app state)
journalctl -u server-restic-backup -f                # progress
restic -r /backup/server-restic snapshots            # needs RESTIC_PASSWORD_FILE (below)
```

For manual restic commands:

```bash
export RESTIC_PASSWORD_FILE=/run/secrets/server-restic-repo-password
```

Failures retry hourly (`StartLimitIntervalSec = 0`); a flaky cloud phase must
not leave the offsite copy a week behind.

## Restore

```bash
# from the local repo (paths in snapshots start with /persist)
sudo RESTIC_PASSWORD_FILE=/run/secrets/server-restic-repo-password \
  restic -r /backup/server-restic restore latest --target /tmp/restored

# cloud-only (local disk dead): native backend, no proxy to start
sudo env RESTIC_PASSWORD_FILE=/run/secrets/server-restic-repo-password \
  bash -c 'auth_config=$(base64 -d /run/secrets/filen-auth-config)
  export RCLONE_CONFIG_FILEN_TYPE=filen
  export RCLONE_CONFIG_FILEN_EMAIL=$(jq -r .email <<<"$auth_config")
  export RCLONE_CONFIG_FILEN_PASSWORD=$(rclone obscure "$(jq -r .password <<<"$auth_config")")
  export RCLONE_CONFIG_FILEN_API_KEY=$(rclone obscure "$(jq -r .apiKey <<<"$auth_config")")
  restic -r "rclone:FILEN:90_BACKUPS/server-restic" snapshots'
```

The repo password is required for every path — if Bitwarden, sops and the
server are all lost, the backups are unreadable by design.

## Bring-up / verification status

- 2027-01-02 webdav proxy eliminated (branch `vibe/webdav-proxy-elimination`,
  same change as the xps job — see [restic-backup.md](restic-backup.md)
  verification status for the full premise findings): `filen-webdav-proxy.service`
  deleted, the script's cloud phase now sets the native-backend env from
  `/run/secrets/filen-auth-config` (no start/stop/probe around it), sops
  declarations of `filen-webdav-user`/`filen-webdav-pass` removed. A/B evals
  vs main: systemd.services −`filen-webdav-proxy` only, sops secrets −the
  two webdav creds only, all other ExecStart store paths byte-identical.
  **→ switch deployed + verified 2027-01-02** (over ssh):
  `/run/current-system` = `5k71wjgh…` (merged main incl. the bookorbit
  OIDC commits), `filen-webdav-proxy.service` gone, no listener on
  1902, old webdav secrets gone from `/run/secrets`, deployed script
  `qm56qhdns…` (the A/B-verified build), `/run/secrets/filen-auth-config`
  present, `filen-sync` user unit active (one transient restart at
  switch time from an unrelated CLI update-check network error, stable
  since). **→ first native-path run executed + verified 2027-01-02
  03:32–03:48** (user sudo `systemctl start server-restic-backup.service`):
  exit 0 in 980 s — local snapshot `9c574c3f` (159.662 GiB, parent
  `b8c00bbb`), **cloud copy 139/139 packs through the native backend**
  in 12:27 → cloud snapshot `386782b7`, forget keep-4 per policy on
  both repos, monthly check "no errors were found" (4/4 snapshots),
  monitor ok/cf 0 (backup.prom last_success 03:48:31, duration 980 s,
  2.2 GiB uplink). Independent read-only proof from xps via the native
  backend: `rclone lsf FILEN:90_BACKUPS/server-restic/snapshots` lists
  `386782b7378df4…` — the exact snapshot file just saved. The item is
  fully closed on both hosts; the Sat 06:00 timer rides this path from
  now on.
- The proxy + rclone + `restic copy` route itself was validated live from xps
  on 2026-12-06 (see [restic-backup.md](restic-backup.md)); this job reuses
  the identical mechanics with its own repo path and password.
- Switched live 2026-12-13 08:21: sops deployed
  `server-restic-repo-password` / `filen-webdav-user` / `filen-webdav-pass`,
  the timer is armed (next elapse Sat 06:00) and the proxy unit is in place.
- Proxy route pre-validated from the server 2026-12-13: the exact
  `webdavProxy` command as `cookiegigi` on :1902 — up in 3 s, `HTTP 401`
  unauthenticated, `HTTP 207` PROPFIND with the sops creds, cleanly stopped.
- First start 2026-12-13 08:30 **failed** (and proved the monitoring chain:
  the EXIT trap recorded the failure, `homelab_backup_consecutive_failures
  1` on the node-exporter endpoint within the same minute): system services
  have neither `$HOME` nor `$XDG_CACHE_HOME`, so `restic backup` died with
  "unable to locate cache directory" — the repo itself initialized fine.
  Fixed same day: `RESTIC_CACHE_DIR=/data/cache/server-restic` (hot-cache
  tier, persistent, outside the backup set), and the repo-exists probe
  changed from `restic snapshots` (exits 1 on a valid-but-empty repo — the
  retry would have re-inited and died) to `restic cat config`. Both verified
  empirically before shipping.
- First run 2026-12-13 08:33→09:23 (49:34 wall, 45 min CPU): local snapshot
  `36fa37e1` (26:12, 1,167,909 files / 123.455 GiB processed, 95.295 GiB
  added, 66.649 GiB stored), cloud repo `50a2ab7371` at
  `90_BACKUPS/server-restic` initialized through the proxy, `restic copy`
  uploaded in ~23 min, both `forget` policies applied clean.
- Second run the same day (09:26, 62 s end-to-end): `using parent snapshot
  36fa37e1`, 113 changed files / 118 MiB added (26 MiB stored), snapshot
  `b4414475` — the incremental path and the weekly cadence verified.
- Restore drill passed: path-scoped restore of paperless from the local
  repo, sha256 of the largest pre-snapshot file identical live vs restored
  (the drill script only cleans up after the identical check — its cleanup
  completed), cloud snapshots listed through the proxy, proxy stopped by
  the trap.
- False alarm chased and closed: the set *looked* 5× too big until it
  turned out unprivileged `du` silently skips the service-owned dirs (see
  the sizing pitfall above) — the excludes work; the repo storing 66.6 GiB
  is itself proof the 97 GiB `~/Sync` mirror is not in it.
