# Filen sync — ~/Sync

The Filen drive (account `filen.io@sl.cookiegigi.com`, 2.5 TiB plan) mirrors
into `~/Sync` via the official CLI's two-way sync — the same engine as the
Filen desktop app. This is a *sync*, not a mount: files live on local disk,
keep working offline, and count as the second copy for backup purposes.

## Remote layout

The drive is organized as a Johnny Decimal tree:

```
00_IN_PROGRESS  00_INBOX          10_FAMILY_CIVIL_STATUS
20_GUILLAUME_FR 21_GUILLAUME_MY   30_NURFARAIN_FR 31_NURFARAIN_MY
40_HOUSING_FR   41_HOUSING_MY     50_CAR 51_CAR_FR
60_VOYAGE       61_SORTIE         70_BUDGET 71_IMPOT_FR
80_PHOTOS (83.6G) 81_VIDEO 82_GAMES 83_BOOKS 85_MAIL
90_BACKUPS (excluded)  99_ARCHIVE
```

## What is wired where

| Piece | Location | Notes |
|-------|----------|-------|
| Sync pairs registry | `modules/home/cookiegigi/programs/backup.nix` → `~/.config/filen-cli/syncPairs.json` | store symlink; the CLI only reads it (verified vs filen-cli 0.0.36) — edit the Nix, rebuild |
| Daemon | `systemd.user.services.filen-sync` | `filen --quiet sync --continuous`, restarts on failure, nice 10 / best-effort IO (first population is ~95G) |
| Daemon state | `~/.config/filen-cli/` (persisted) | session, sync DB, ignorer cache — survives reboots |
| Local mirror | `~/Sync` (persisted) | two-way: edits, adds and deletions propagate in both directions |
| Ignore rules | `ignore = ["90_BACKUPS/"]` in the pair | daemon writes them to `~/Sync/.filenignore` on every start — never edit that file |

Exclusions in effect:

- `90_BACKUPS/` — machine/server backup tier (server instances zip, LUKS
  header, config tar snapshots, credentials). Intentionally **not** mirrored
  to the laptop; it is served by the backup tooling instead (see
  `docs/backup-secrets.md`, restic/btrbk TODO).
- All dotfiles (`excludeDotFiles`), so Filen's `/.filen` metadata and the
  daemon-written `.filenignore` stay local/cloud-internal and never
  round-trip through the sync.
- The Filen trash never syncs in any mode.

`ignore` patterns are gitignore syntax relative to the pair root
(`~/Sync` ↔ `/`). To change what syncs: edit the `ignore` list in
`modules/home/cookiegigi/programs/backup.nix`, rebuild, then
`systemctl --user restart filen-sync`.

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

## Retiring the old Documents/Pictures (pending)

`~/Documents` (600M) and `~/Pictures` (66M) are the pre-organization local
copies — their content already lives in the JD tree (spot-checked:
`Documents/carte_id.pdf` ↔ `/20_GUILLAUME_FR/01_ID/carte_id.pdf`). After the
first sync completes and a few files are verified, retire them:

1. Repoint the Obsidian vault (`modules/home/cookiegigi/programs/obsidian.nix`
   targets `Documents/Obsidian`) at its synced home — pick its JD location
   first, and don't run two live vaults at once.
2. Repoint the screenshot scripts in `modules/home/cookiegigi/programs/niri/default.nix`
   (they write `~/Pictures/Screenshots`; the cloud already has
   `/80_PHOTOS/Screenshots`).
3. Delete `~/Documents` and `~/Pictures`, then drop both entries (and
   `Documents`/`Pictures`) from `modules/home/cookiegigi/persistence.nix`.

## Alternatives not used

- `filen mount <path>` — FUSE network drive (read-through, nothing cached,
  no offline copy, dies with connectivity). Good for a quick look at a folder
  that is deliberately excluded from the sync; not a backup.
- `filen webdav` / `filen s3` — expose the drive as WebDAV/S3 endpoints for
  other tools; the sync covers what this machine needs.
