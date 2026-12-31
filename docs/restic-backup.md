# Restic 3-2-1 backup — xps

Weekly (Sun 04:15, `restic-backup.timer`, `Persistent` — a missed run
catches up on wake, or at next boot when powered off via the persisted
stamp dir `~/.local/share/systemd/timers`) restic snapshots of
`/persist/home/cookiegigi` — the
exact set `persistence.nix` curates — into **two encrypted repos**, giving
three copies on two media with one offsite:

| Copy | Location | Medium |
|------|----------|--------|
| 1 | the live tree on the laptop (NVMe) | — |
| 2 | `rest:https://restic.cookiegigi.com/xps` → server `/backup/xps-restic` (HDD behind `medialuks`) | on-site second disk |
| 3 | `rclone:FILEN:90_BACKUPS/xps-restic` on the Filen drive (2.5 TiB plan) | offsite cloud |

Copy 3 rides `restic copy` from the LAN repo — the laptop never re-reads
the tree for the cloud copy, only missing blobs go over the uplink. The
cloud repo is reached through `filen webdav` (localhost:1901; started and
killed by the backup script; its `--w-user/--w-password` are proxy-specific
sops credentials, not Filen account credentials) + rclone's webdav backend.
`90_BACKUPS/` is sync-ignored, so repo files never land in `~/Sync`.

Why restic over btrbk (decision 2026-12-06): client-side encryption under a
per-repo password (both ends already LUKS, but the HDD copy is opaque even
to a server-side compromise), file-granular restores, built-in retention +
`check`, and no root path — btrfs send/receive would need root on both ends
and ships plaintext. btrbk remains the candidate for server-local
`/media` snapshots later.

## Secrets — `secrets/backup.yaml` (sops, both repo age recipients)

| Key | Used by | Notes |
|-----|---------|-------|
| `restic-repo-password` | xps: `RESTIC_PASSWORD_FILE` | **the only key to both repos** — save a Bitwarden copy (`bwu`, new item). Retrieve: `sops -d secrets/backup.yaml` |
| `restic-rest-password` | xps: `RESTIC_REST_PASSWORD` | HTTPS Basic Auth user `xps` via Caddy at `restic.cookiegigi.com` |
| `restic-htpasswd` | server: `services.restic.server.htpasswd-file` | bcrypt line for user `xps`, deployed to `/run/secrets/restic-htpasswd`, owner `restic` |
| `filen-webdav-user` / `filen-webdav-pass` | xps: the `filen webdav` proxy | plaintext; the script derives rclone's obscured form at runtime |

Two auth layers protect the LAN repo: HTTPS Basic Auth (bcrypt) + restic's
client-side repo password. Filen already requires the account itself. When
moving from plaintext HTTP, rotate `restic-rest-password` and
`restic-htpasswd` together; the repo password is not sent to the REST server
and does not change.

## Transport — Caddy HTTPS

xps pins `restic.cookiegigi.com` to `192.168.1.49` in `networking.hosts`
(`modules/desktop/core-desktop.nix`), so public fallback DNS cannot divert a
backup through Cloudflare Tunnel. Caddy terminates the publicly trusted TLS
certificate and enforces `private_only`. It forwards to rest-server at
`10.89.100.1:8200` over the `Internal=true` `home-assistant-proxy` network;
the firewall permits only Caddy at `10.89.100.2`, and direct LAN port 8200 is
closed. Authelia is deliberately not involved because restic uses Basic Auth,
not interactive SSO. No Cloudflare Tunnel ingress route may be added for this
subdomain.

Residual: the Caddy → rest-server hop is plain HTTP inside that internal
network. Basic Auth is therefore visible to host/container-level observers on
the server, but not on the LAN. End-to-end encryption would require the direct
TLS or SFTP alternatives instead.

The Caddy container is raw Quadlet: a switch updates the generated unit but
does not recreate the running container. After changing its Caddyfile, run
`ssh -t server sudo systemctl restart caddy` (a brief interruption of all
Caddy-proxied services) and confirm the journal loads the new domain before
switching clients. Live on 2026-12-31, the first HTTPS probes returned the
wildcard site's empty 200 until this restart; afterwards health/repo returned
the expected 204/401.

Phase 0 requests `https://restic.cookiegigi.com/healthz` without credentials
and expects HTTP 204 from rest-server. Connection failure or timeout exits 75
for the hourly away-from-home retry; certificate errors, unexpected HTTP
statuses, and other routing failures fail loudly.

Rollback is the previous server and xps generations (direct HTTP). For a
staged migration, first deploy the Caddy route and backend allowance while the
old listener/firewall remains, verify HTTPS, and switch xps; then deploy the
final backend bind/firewall lockdown in this configuration. Keep the previous
generations until a live restore drill passes.

## Retention

- LAN repo: `forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune` every run.
- Filen repo: same `forget` (no weekly prune — WebDAV prune rewrites packs), then on the first run of each month: `prune` + `check` on the cloud repo and `check` on the LAN repo.

## Excludes (`restic-excludes` in `programs/backup.nix`)

Regenerable bulk that would bloat every snapshot: `.cache/uv`,
`.cache/opencode`, `.cache/pnpm` (pnpm's content store),
`**/node_modules|\.venv|target|\.direnv`, Steam +
Heroic game libraries (saves live in `~/Sync/82_GAMES`), the mbsync
staging Maildir (the 85_MAIL tars are the copy),
homelab `images/.storage` (regenerable container blobs), `**/.Trash-*`.
~120 GiB effective source out of 190 GiB on disk.

## Operations

```bash
systemctl --user list-timers restic-backup*         # next elapse
systemctl --user start restic-backup.service        # manual run
journalctl --user -u restic-backup -f               # progress
restic -r rest:https://restic.cookiegigi.com/xps snapshots   # needs the env below
```

The unit exports `RESTIC_REST_USERNAME=xps`,
`RESTIC_REST_PASSWORD`, `RESTIC_PASSWORD_FILE=/run/secrets/restic-repo-password`
from sops (`/run/secrets`, 0400, this user). For manual restic commands,
source the same env:

```bash
export RESTIC_PASSWORD_FILE=/run/secrets/restic-repo-password
export RESTIC_REST_USERNAME=xps
export RESTIC_REST_PASSWORD="$(cat /run/secrets/restic-rest-password)"
```

Away from home: phase 0 exits 75 when `restic.cookiegigi.com` is unreachable
and the unit retries hourly (`StartLimitIntervalSec = 0`); the cloud phase
only runs after the LAN phase, so one successful run covers both copies. The
xps hosts pin keeps this check on the LAN instead of public DNS.

## Monitoring

The script runs `set -euo pipefail` — **any** phase failure now fails
the unit (hourly retry); before the monitoring work a failed
`restic backup` still reached `echo done` and exited 0. An EXIT trap
records every run into persisted `~/.local/state/backup-monitor/`
(`restic.json` + `events.log`), a daily noon `backup-freshness-check`
timer toasts when the last success is older than 2 months (weekly
re-nag), and 3 consecutive failures toast immediately. Contract, knobs,
and test recipes: `docs/backup-monitoring.md`.

## Restore

```bash
# single file (LAN repo) — dump writes the file content to --target
restic -r rest:https://restic.cookiegigi.com/xps \
  dump latest /persist/home/cookiegigi/nixos/docs/restic-backup.md \
  --target /tmp/restic-backup.md

# whole tree
restic -r rest:https://restic.cookiegigi.com/xps restore latest --target /tmp/restored

# cloud-only restore (server down): start the proxy, then
filen webdav --w-user "$(cat /run/secrets/filen-webdav-user)" \
  --w-password "$(cat /run/secrets/filen-webdav-pass)" \
  --w-hostname 127.0.0.1 --w-port 1901 &
export RCLONE_CONFIG_FILEN_TYPE=webdav RCLONE_CONFIG_FILEN_URL=http://127.0.0.1:1901
export RCLONE_CONFIG_FILEN_VENDOR=other
export RCLONE_CONFIG_FILEN_USER="$(cat /run/secrets/filen-webdav-user)"
export RCLONE_CONFIG_FILEN_PASS="$(rclone obscure "$(cat /run/secrets/filen-webdav-pass)")"
restic -r rclone:FILEN:90_BACKUPS/xps-restic snapshots
```

`restore --path` only filters which snapshot `latest` selects; it does not
select a file inside that snapshot. Use `dump` for one file, or the
`snapshotID:subfolder` syntax documented by `restic help restore` for a
directory.

The repo password is required for every path — if BW, sops and the laptop
are all lost, the backups are unreadable by design.

## Verification status

- 2026-12-31 Caddy HTTPS migration (stage 1 live): `nix fmt` + `nix flake
  check` green (all four configs), xps/server toplevels built, and Caddy adapt
  route assertions passed. Stage-1 server generation `5pcf79p…` and xps
  `dwq4qp3…` matched the built artifacts. The raw Caddy container needed a
  manual restart at 15:37; afterwards its journal carried the restic domain,
  HTTPS health returned 204, unauthenticated repo returned 401, and old HTTP
  returned 204. Read-only HTTPS snapshots succeeded. The approved incremental
  run took 56 s: LAN `bb54edee` (765.875 MiB added), cloud `c06c8de0` (30 packs),
  monitor `ok` with zero consecutive failures. A single-file `restic dump`
  was sha256-identical (`2b8fefdf…`). The stage-1 generations remained the
  rollback path until the final-cutover record below passed.
- 2026-12-31 final rotation + lockdown (live): rotated only
  `restic-rest-password` + `restic-htpasswd`; the repo password did not
  change. Fresh eval/live generations matched: server `4dxwjhl…`, xps
  `g6c54bv…`; no xps system/user units failed. The final server switch
  initially left the old stage-1 `*:8200` socket active, and systemd logged
  that the changed unit was not functional until restarted. After the
  explicit socket+service restart, `ss` showed exactly `10.89.100.1:8200`;
  the restic socket/service, Caddy, and internal-network units were active,
  and htpasswd was `restic:restic` 0400. Before the xps switch, the old
  credential received 401; afterwards, the new credential listed all
  snapshots. Caddy health returned 204 and direct
  `http://192.168.1.49:8200/healthz` failed with curl 28. Authoritative
  Cloudflare DNS (`gail.ns.cloudflare.com`, also 1.1.1.1 and 8.8.8.8)
  returned only private A `192.168.1.49`, with no CNAME/AAAA. Live
  cloudflared config v7 listed ingress only for auth/photo/wger plus a
  default 404; restic was absent. No independent external HTTP probe was
  possible because no public address/tunnel route is published. The approved
  post-lockdown run took 27 s: 27 new + 28 changed files, 29.246 MiB added
  (9.992 MiB stored), LAN `692a4b38`, cloud `31eceb36` (5 packs), retention
  applied, monitor `ok`/cf 0. Retention removed the prior same-day
  `bb54edee`/`c06c8de0` pair as configured. A single-file `restic dump` from
  `692a4b38` was cmp- and sha256-identical:
  `53b8a6e1cbda1c38e6f2bedcabacbc2d17e157c08d78b411a8caa2128dcfb8e6`.
- 2026-12-06 route test (live Filen account): `filen webdav` proxy up,
  rclone webdav listing, `restic init/backup/restore` through
  `rclone:FILEN:90_BACKUPS/restic-route-test`, sha256-identical round-trip,
  test repo purged to Filen trash.
- First real run (2026-12-06, ~4.5 h end-to-end): LAN snapshot `344921da`
  (113.420 GiB, 11:22; backup+forget+prune ≈ 1 h25) on the server repo,
  cloud copy `00152216` ≈ 3 h10 uplink-bound (~33 packs/min through the
  proxy), monthly housekeeping branch ran (cloud prune + check on both
  repos). Verified independently after the run: `restic check` clean on
  both repos (LAN `1bd417b2`, cloud `a947ca7a`); restore drill on
  `mail-20261206.tar.zst` (440 MB): LAN `restic restore --verify` in 22 s
  and cloud `restic dump`, both sha256 `e41f9891…df88f3` identical to the
  source. Timer armed — next elapse Sun 2026-12-13 04:15.
