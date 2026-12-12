# Filen sync — ~/Sync

The Filen drive (account `filen.io@sl.cookiegigi.com`, 2.5 TiB plan) mirrors
into `~/Sync` via the official CLI's two-way sync — the same engine as the
Filen desktop app. This is a *sync*, not a mount: files live on local disk,
keep working offline, and count as the second copy for backup purposes.

Both machines — **xps and server** — keep their own two-way mirror of the
same drive. The wiring lives in `programs/filen-sync.nix`, imported by both
homes (`programs/default.nix` + `programs/default-server.nix`); the daemon
on each machine resolves conflicts the same way the desktop app does
(last writer wins, losers land in trash).

## Remote layout

The drive is organized as a Johnny Decimal tree:

```
00_IN_PROGRESS  00_INBOX          10_FAMILY_CIVIL_STATUS
20_GUILLAUME_FR 21_GUILLAUME_MY   30_NURFARAIN_FR 31_NURFARAIN_MY
40_HOUSING_FR   41_HOUSING_MY     50_CAR 51_CAR_FR
60_VOYAGE       61_SORTIE         70_BUDGET 71_IMPOT_FR
80_PHOTOS (83.6G) 81_VIDEO 82_GAMES 83_BOOKS 84_NOTES 85_MAIL
90_BACKUPS (excluded)  99_ARCHIVE
```

## What is wired where

| Piece | Location | Notes |
|-------|----------|-------|
| Sync pairs registry | `modules/home/cookiegigi/programs/filen-sync.nix` → `~/.config/filen-cli/syncPairs.json` | store symlink; the CLI only reads it (verified vs filen-cli 0.0.36) — edit the Nix, rebuild |
| Daemon | `systemd.user.services.filen-sync` (both homes) | `filen --quiet sync --continuous`, restarts on failure, nice 10 / best-effort IO (first population is ~95G) |
| Daemon state | `~/.config/filen-cli/` (persisted) | session, sync DB, ignorer cache — survives reboots |
| Local mirror | `~/Sync` (persisted) | two-way: edits, adds and deletions propagate in both directions |
| Ignore rules | `ignore = ["90_BACKUPS/"]` in the pair | daemon writes them to `~/Sync/.filenignore` on every start — never edit that file |

Exclusions in effect:

- `90_BACKUPS/` — machine/server backup tier (server instances zip, LUKS
  header, config tar snapshots, credentials). Intentionally **not** mirrored
  to either client; it is served by the backup tooling instead (see
  `docs/backup-secrets.md`, restic/btrbk TODO).
- All dotfiles (`excludeDotFiles`), so Filen's `/.filen` metadata and the
  daemon-written `.filenignore` stay local/cloud-internal and never
  round-trip through the sync.
- The Filen trash never syncs in any mode.

`ignore` patterns are gitignore syntax relative to the pair root
(`~/Sync` ↔ `/`). To change what syncs: edit the `ignore` list in
`modules/home/cookiegigi/programs/filen-sync.nix`, rebuild, then
`systemctl --user restart filen-sync`.

## Machine bring-up

The daemon starts with `default.target` and retries every 10 s until it
can log in, so the only manual step on a new machine is the one-time
authentication (credentials then persist in `~/.config/filen-cli`):

```bash
filen          # interactive: email + password (2FA if enabled), save them
```

Headless machines (the server — no desktop keyring): the CLI first tries
to store its credentials crypto key in the platform Secret Service and
fails (`Couldn't access platform secure storage … libsecret`). This is
expected — answer **yes** to the follow-up prompt *"Use less secure
unencrypted local credential storage instead?"* and the CLI writes an
auth config into `~/.config/filen-cli/` instead (`filen help libsecret`).
That file is plaintext at rest (LUKS + 0700 home are the only guards) and
is what the daemon auto-authenticates from; `filen logout` removes it.
Desktop machines (xps) keep credentials keyring-encrypted.

- **xps**: populated 2026-12-04 (see the retirement section below).
- **server**: added 2026-12-12 — full mirror like the laptop, same ignore
  list. The Filen account password is not in sops, so the login is
  interactive by design (same as xps's first run, `docs/backup-secrets.md`).

## Operations

```bash
systemctl --user status filen-sync        # running?
journalctl --user -u filen-sync -f        # errors land here (--quiet hides cycle chatter)
filen sync sync                           # one-shot manual run of the pair (alias "sync")
filen ls /                                # cloud side
```

Two-way semantics worth remembering: deleting a file in `~/Sync` moves the
cloud copy to the Filen trash; deleting from the cloud (web/app) makes the
daemon drop the local copy into its local trash rather than hard-deleting.

## First population

The initial download is ~95G (dominated by `80_PHOTOS`, 83.6G). It runs in
the background at low priority; expect hours to a day depending on bandwidth.
Verify with `du -sh ~/Sync` over time.

## Retired: the old Documents/Pictures (2026-12-04)

The pre-organization copies are gone. Everything they held either already
had a byte-identical cloud twin or was migrated into the JD tree first:

- `Documents/Couple/Couple` — the real Obsidian vault (PARA, 525 files)
  → `84_NOTES/Couple`; registered in
  `modules/home/cookiegigi/programs/obsidian.nix` (its `.obsidian` config
  stays device-local — dotfiles never sync)
- `Documents/{A1,A2}` (Édito course) → `20_GUILLAUME_FR/50_STUDY/francais/`;
  A1's git history also lives on GitHub (`CookieGigi/edito-a1`, private —
  `.git` is dot-excluded from the sync)
- `Pictures/Screenshots` (105 files) → `80_PHOTOS/Screenshots`, which the
  niri screenshot scripts now target as their write path
- `carte_id.pdf` and `Scan_20260514.pdf` were sha256-identical in the cloud
  (`20_GUILLAUME_FR/01_ID`, `30_NURFARAIN_FR/60_HOUSE`); the May
  `JDD000727115.pdf` render was superseded by the Sept copy in
  `30_NURFARAIN_FR/40_VISA/renouvellement/`; `ressource.docx` went with the
  Édito material; two unidentified loose files went to `00_INBOX`
- `Pictures/Wallpapers` duplicated the repo copy niri already uses;
  `Couple/.opencode` (62M agent runtime state) and the empty registered
  `Documents/Obsidian` vault were dropped as regenerable/stateless

`Documents` and `Pictures` are no longer persisted
(`modules/home/cookiegigi/persistence.nix`). HM merges `obsidian.json`
rather than rewriting it, so the stale entry for the old empty vault was
pruned by hand after the switch.

## Alternatives not used

- `filen mount <path>` — FUSE network drive (read-through, nothing cached,
  no offline copy, dies with connectivity). Good for a quick look at a folder
  that is deliberately excluded from the sync; not a backup.
- `filen webdav` / `filen s3` — expose the drive as WebDAV/S3 endpoints for
  other tools; the sync covers what this machine needs.
