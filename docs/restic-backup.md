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
| 2 | `rest:https://restic.cookiegigi.com/xps` → server `/backup/xps-restic/xps` (HDD behind `medialuks`) | on-site second disk |
| 3 | `rclone:FILEN:90_BACKUPS/xps-restic` on the Filen drive (2.5 TiB plan) | offsite cloud |

Copy 3 rides `restic copy` from the LAN repo — the laptop never re-reads
the tree for the cloud copy, only missing blobs go over the uplink. The
cloud repo is reached through rclone's **native `filen` backend** — no
local proxy since 2027-01-02 (docs/TODO.md security review, branch
`vibe/webdav-proxy-elimination`): the backend talks straight to the Filen
API, authenticating with the email + password + apiKey fields of the Filen
CLI auth config (sops `filen-backup-auth`, `secrets/filen.yaml` — the same
blob the server's filen-sync daemon uses; the SDK derives the account
master key from the password, the apiKey replaces the interactive login).
No loopback listener to pre-bind/sniff, no port, no credentials in argv
(process env is owner-readable only, unlike cmdline). The old route
(`filen webdav` on localhost:1901 + rclone's webdav backend with
proxy-specific sops credentials) was retired with it.
`90_BACKUPS/` is sync-ignored, so repo files never land in `~/Sync`.

Why restic over btrbk (decision 2026-12-06): client-side encryption under a
per-repo password (both ends already LUKS; the original server-opacity
property changed with root retention on 2026-12-31 — see below),
file-granular restores, built-in retention + `check`, and no root path —
btrfs send/receive would need root on both ends and ships plaintext. btrbk remains the candidate for server-local
`/media` snapshots later.

## Integrity boundary — append-only LAN + root retention (2026-12-31)

- `services.restic.server.appendOnly = true` on the server. The xps REST
  client can initialize, back up, copy, list, check, and restore, but
  snapshot/data `DELETE` requests receive HTTP 403. Restic lock-file cleanup
  remains allowed, so normal backups do not leave stale locks.
- rest-server's `dataDir` is `/backup/xps-restic`, but URL `/xps` selects the
  nested repository `/backup/xps-restic/xps` (live `HEAD /xps/config` = 200,
  `HEAD /config` = 404). Direct local maintenance must use that nested path.
- The xps job no longer runs LAN `forget`, `prune`, or `check`. New
  `xps-restic-maintenance.service` / `.timer` runs as root on the server every
  Sunday 06:30 (`Persistent`), directly against `/backup/xps-restic/xps`, with the
  existing weekly 8 / monthly 12 / yearly 3 policy and a monthly check. It
  retries hourly on failure and never initializes the repo.
- **Shared file access:** rest-server uses `--group-accessible-repos` with
  umask `0007`; maintenance runs as `root:restic` with umask `0007`. New
  rest-server files are `0660` and direct-restic files are `0440`, with
  `0770` directories, so the REST user can read root-created indexes. The
  `restic` group has no other members and still cannot read the root-only
  repo password. `users.users.restic.homeMode = "0770"` stops activation from
  resetting the data directory root to `0700`. Existing `0600`/`0700` files in
  the nested repository need the one-time `chgrp` + `chmod -R g+rwX` migration
  after the switch, as detailed below.
- **Accepted trust tradeoff:** `restic-repo-password` is now deployed to root
  on the server as well as to xps. Automated restic retention requires
  decryption, so **server root can now decrypt both xps repos** (they still
  share one password). A stolen HDD alone remains encrypted; a server-root
  compromise is no longer opaque to the backup contents.
- The Filen copy is **not** append-only. `90_BACKUPS` being sync-ignored only
  keeps repo files out of `~/Sync`; xps still has the Filen account login and
  cloud repo credentials and can delete cloud data. The new boundary protects
  the LAN copy from xps/network deletion, not the cloud copy from account
  compromise.

## Secrets — `secrets/backup.yaml` (sops, both repo age recipients)

| Key | Used by | Notes |
|-----|---------|-------|
| `restic-repo-password` | xps backup/copy; server root `xps-restic-maintenance` | **the only key to both repos** — save a Bitwarden copy (`bwu`, new item). Server root can decrypt both repos as of 2026-12-31. Retrieve: `sops -d secrets/backup.yaml` |
| `restic-rest-password` | xps: `RESTIC_REST_PASSWORD` | HTTPS Basic Auth user `xps` via Caddy at `restic.cookiegigi.com` |
| `restic-htpasswd` | server: `services.restic.server.htpasswd-file` | bcrypt line for user `xps`, deployed to `/run/secrets/restic-htpasswd`, owner `restic` |
| `filen-backup-auth` | xps: rclone native filen backend (cloud phase) | the Filen CLI auth config blob — `secrets/filen.yaml`, key `filen-auth-config` (same blob as the server's filen-sync daemon; deployed under a different name so the desktop CLI symlink keeps dangling). The script extracts email/password/apiKey and derives rclone's obscured form at runtime. The old `filen-webdav-user`/`filen-webdav-pass` entries still sit encrypted in `secrets/backup.yaml` (root-only age key prevents user-side edits) but are no longer declared anywhere — harmless, sops-nix only deploys declared secrets |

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

- LAN repo: root-side `xps-restic-maintenance.timer` (Sun 06:30, `Persistent`)
  runs `forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune`
  directly on `/backup/xps-restic/xps`, then `check` in the first 7 days of the
  month. The append-only REST endpoint rejects client-side deletion.
- Filen repo: unchanged xps-side `forget --keep-weekly 8 --keep-monthly 12`
  (no weekly prune — WebDAV prune rewrites packs), then on the first run of
  each month: cloud `prune` + `check`. The cloud repo remains mutable by xps.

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

### Server-side LAN retention

```bash
ssh server systemctl list-timers xps-restic-maintenance*
ssh -t server sudo systemctl start xps-restic-maintenance.service
ssh -t server sudo journalctl -u xps-restic-maintenance -f
ssh server curl -s localhost:9100/metrics | grep homelab_backup
```

The maintenance job reads `/run/secrets/restic-repo-password` as root and
writes the `xps-restic-maintenance` monitor state plus
`/run/node-exporter/backup-xps-restic-maintenance.prom`. It needs `/backup`,
`/persist`, and `/data` mounted; `RequiresMountsFor` enforces that ordering.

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

Server-side LAN retention uses the server `backup-state` contract under the
separate job name `xps-restic-maintenance`. Its metrics live in
`/run/node-exporter/backup-xps-restic-maintenance.prom` (the existing
`backup.prom` remains server-restic-only), are re-emitted at boot, and feed
the 9-day `xps_backup_maintenance_stale` Grafana alert. `/backup` was added to
the existing Btrfs `disk_low` rule so retention failures cannot grow the HDD
unnoticed.

## Restore

```bash
# single file (LAN repo) — dump writes the file content to --target
restic -r rest:https://restic.cookiegigi.com/xps \
  dump latest /persist/home/cookiegigi/nixos/docs/restic-backup.md \
  --target /tmp/restic-backup.md

# whole tree
restic -r rest:https://restic.cookiegigi.com/xps restore latest --target /tmp/restored

# cloud-only restore (server down): native backend, no proxy to start
auth_config=$(base64 -d /run/secrets/filen-backup-auth)
export RCLONE_CONFIG_FILEN_TYPE=filen
export RCLONE_CONFIG_FILEN_EMAIL=$(jq -r .email <<<"$auth_config")
export RCLONE_CONFIG_FILEN_PASSWORD=$(rclone obscure "$(jq -r .password <<<"$auth_config")")
export RCLONE_CONFIG_FILEN_API_KEY=$(rclone obscure "$(jq -r .apiKey <<<"$auth_config")")
unset auth_config
restic -r rclone:FILEN:90_BACKUPS/xps-restic snapshots
```

`restore --path` only filters which snapshot `latest` selects; it does not
select a file inside that snapshot. Use `dump` for one file, or the
`snapshotID:subfolder` syntax documented by `restic help restore` for a
directory.

The repo password is required for every path — if Bitwarden and every sops
deployment are lost, the backups are unreadable by design.

## Activation and rollback (live 2026-12-31)

Activation is complete; the evidence is in **Verification status** below. The
deployed server is `j37w3kxn…` from commit `85aa5f9`; its maintenance script
and unit both use `/backup/xps-restic/xps` in `RESTIC_REPOSITORY` and
`RequiresMountsFor`. The parent `/backup/xps-restic` remains rest-server's
data directory, not the repository itself.

For a future restore onto a new disk, rest-server's group flag does not change
existing modes. After the switch, run `ssh -t server sudo chgrp -R restic
/backup/xps-restic` and `ssh -t server sudo chmod -R g+rwX
/backup/xps-restic`, then verify with `ssh -t server sudo stat -c %U:%G:%a
/backup/xps-restic /backup/xps-restic/xps /backup/xps-restic/xps/config`.
Activation reapplies `homeMode = "0770"`, so routine switches preserve the
parent mode; the completed 2026-12-31 migration does not need repeating.

Rollback, only if required, remains reverse order: disable append-only on the
server **first**, then restore the old xps generation. The old xps script runs
LAN `forget --prune` and would fail before its cloud phase against an
append-only server. Rolling back only the server leaves the new xps job
working but stops automated LAN retention.

## Verification status

- 2027-01-02 webdav proxy eliminated (branch `vibe/webdav-proxy-elimination`,
  docs/TODO.md security item) — cloud phase now rides rclone's native
  `filen` backend (password mode: email + password + apiKey from the sops
  `filen-backup-auth` blob = `secrets/filen.yaml` key `filen-auth-config`).
  Premise findings that shaped the design: the backend's API-key-only auth
  is impossible (the SDK derives the master key from the password in every
  auth version — rclone v1.76.1 `backend/filen/filen.go` → filen-sdk-go
  v0.0.42 `NewWithAPIKey`); the `password="INTERNAL"` TSConfig mode hits a
  CLI-v0.0.36-vs-SDK-v0.0.42 format mismatch (export gives PKIX public
  keys, the SDK parses PKCS#1); password mode needs no RSA parsing at all.
  Feasibility proven read-only before any edit: native listing of
  `90_BACKUPS/xps-restic` identical to `filen ls` (config/data/index/keys/
  locks/snapshots), same snapshot IDs (`e0657349`…), and a `restic dump`
  of `flake.nix` from `e0657349` sha256 `9c8747ec…f30b1a7` — byte-identical
  to the value the webdav path produced on 2026-12-31. The server's
  deployed blob (`/run/secrets/filen-auth-config`) is field-for-field
  identical to a fresh `filen export-auth-config`, so the existing
  `secrets/filen.yaml` serves both hosts (shared primary age key) — no new
  secret material. A/B evals vs main: xps sops secrets −`filen-webdav-user`/
  −`filen-webdav-pass` +`filen-backup-auth` (key rename, owner cookiegigi
  0400); server systemd.services −`filen-webdav-proxy` only, sops secrets
  −the two webdav creds only; all other unit ExecStart store paths
  byte-identical (mail-backup, freshness-check, xps-restic-maintenance,
  backup-metrics-emit). Built scripts carry no listener/port/argv creds.
  **Live run 2027-01-02 (built script, only the not-yet-deployed
  `/run/secrets/filen-backup-auth` path sed-redirected to the verified
  blob): exit 0 in 792 s** — LAN snapshot `abd6a87f`, cloud copy 98/98
  packs through the native backend (snapshots `45bf96dd` + re-copied
  `d113a8ac`), forget kept 5 / removed the 1 duplicate per policy,
  monthly prune repacked 124.678 MiB + removed 20 old packs (delete and
  upload ops through the native backend), full `restic check` "no errors
  were found", monitor `ok`/cf 0 (`restic ok 792s` in events.log).
  Restore drill: `restic dump 45bf96dd …/flake.nix` sha256
  `4083c3c1…b55376` byte-identical to the local source. **→ merged +
  deployed 2027-01-02**: merge `6773f2c` (clean, no conflicts with the
  parallel bookorbit commits); xps switch live-verified —
  `/run/current-system` = `3l37cj128…` (the verified toplevel),
  `/run/secrets/filen-backup-auth` deployed `cookiegigi 0400`, old
  webdav secrets gone from `/run/secrets`, the desktop daemon's
  `.filen-cli-auth-config` symlink still dangling + `filen-sync`
  active, deployed service = script `b8qw47zn…`. **Deployed service run
  exit 0 in 60 s** through the real sops secret: LAN snapshot
  `340ab401` (parent `abd6a87f`), cloud copy 3/3 packs → `c522ae14`,
  forget per policy, monthly check clean, monitor `ok`/cf 0
  (`restic ok 60s` in events.log). Server switch verified over ssh
  and its first native-path run executed + verified the same morning
  (139/139 packs, check clean — see docs/server-backup.md); both
  hosts now ride the native backend.

- 2026-12-31 append-only + root retention — **LIVE VERIFIED** (commit
  `85aa5f9`, server `j37w3kxn…`): the deployed script `7mipa2hm…` and unit
  `c9bys0j3…` use `/backup/xps-restic/xps` in `RESTIC_REPOSITORY` and
  `RequiresMountsFor`. Parent/repo/config modes are `restic:restic`
  `0770`/`0770`/`0660`. The first authorized backup produced LAN `9794f87b`
  and cloud `7fdef75d` in 34 s with monitor ok/cf 0. Root maintenance then
  completed in 6 s with ok/cf 0, kept `344921da`/`6218a6a2`/`34d11507`/
  `9794f87b`, removed only superseded `692a4b38`, repacked 2 packs, and
  rebuilt indexes. The follow-up REST backup produced LAN `e5027680` and
  cloud `e0657349` in 29 s with ok/cf 0, proving the `PrivateUsers=yes` REST
  identity reads root-created files. The complete post-prune root-owned
  listing was 4 files (2 data + 2 index), all `root:restic` mode `0440`.
  No-cache LAN and cloud dumps of `flake.nix` from `e5027680`/`e0657349`
  were byte-identical to source and each other, SHA-256
  `9c8747ec415197111d1575da2d29b089cb0f1fd86ca1bb61354047722f30b1a7`.
  An authorized live disposable repo `append-only-probe-20261231-175636-66120`
  proved snapshot `a16b1400…` DELETE → 403 and still present afterward;
  real `e5027680` restored identically. The user removed the probe; its
  config HEAD is now 404 while real `/xps/config` is 200, and no WebDAV
  process remains.
- 2026-12-31 nested-path build/disposable verification: `nix fmt`, full
  `nix flake check`, and `git diff --check` passed. A disposable rest-server
  with `--path <tmp>/data` and client URL `/xps` proved the config at
  `<tmp>/data/xps/config`, two backups, DELETE 403, direct prune against the
  nested path while the server ran, one retained snapshot, a clean REST
  check, a byte-identical REST restore, and modes `0770` directories /
  `0660` REST-written files / `0440` direct-restic files. Built-script mocks
  passed success, `cat` failure, forget failure, and monthly check paths;
  none called init.
- 2026-12-31 append-only + root retention — initial implementation
  (branch `vibe/backup-append-only`, historical; live result above): `nix fmt`
  and full `nix flake check` passed for all four configs; final xps/server
  toplevels built as
  `f481a4xs…` / `26pdamas…`. A/B eval against main showed exactly one new
  service, timer, sops declaration, and Grafana rule, with xps user units
  unchanged. Throwaway rest-server 0.15.0 tests proved append-only backup,
  lock cleanup, copy, direct local prune, checks, and byte-identical restores,
  with snapshot deletion rejected by HTTP 403. Group-mode tests produced
  `0660` rest-server files, `0440` direct-restic files, and `0770` directories;
  REST restore after direct prune was byte-identical. Built-script tests
  covered independent multi-job metrics, stale/in-flight boot emit, private
  state modes, and maintenance success/failure/no-init/monthly paths. The
  subsequent cross-UID and live-restore proofs are recorded in the
  live-verified bullet above.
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
