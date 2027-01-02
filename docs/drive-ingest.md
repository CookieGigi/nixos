# Drive-first ingest — the Filen drive is the library

The drive (see [filen.md](filen.md)) is the canonical tree; the server's
`~/Sync` mirror is what the apps read. Anything added to the drive lands in
the mirror within minutes, and the apps pick it up — no manual `/media`
ingest step anymore. Wiring: [drive-ingest.nix](../modules/server/drive-ingest.nix)
+ the container mounts.

## What reads what

| App | Mount (`/srv/sync/*` bind view of the mirror) | In-container path (unchanged) | New content appears |
|-----|---------------------------------------------|-------------------------------|---------------------|
| immich external library | `~/Sync/80_PHOTOS`, `81_VIDEO` | `/media/pictures`, `/media/videos` | on library scan — the watch is load-bearing for the phone pipeline (§ below) |
| jellyfin | `~/Sync/81_VIDEO` | `/media/videos` | on library scan |
| bookorbit | `~/Sync/83_BOOKS` | `/books` | on fs events — watch folders ON (manual UI setting, [LIBRARY-SETTINGS.md](../modules/server/containers/bookorbit/LIBRARY-SETTINGS.md)) |
| paperless | staged from the whole `~/Sync` JD tree | consume dir (`/persist/paperless/consume`) | ≤ 5 min (copy-job timer) |

The `/srv/sync/*` paths are **read-only bind mounts** of the mirror's JD
areas: the mirror lives under the 700 home dir, so the binds expose exactly
those trees through root-owned parents without opening the home. Same
inodes as `~/Sync`, so daemon writes and inotify reach the containers live.
Nothing but the filen daemon may ever write the mirror.

## The paperless staging job

`paperless-drive-ingest` (5-min timer): stages settled files (mtime ≥ 5 min,
so a partially-synced mirror copy is never consumed) from the **whole JD
tree** into the paperless consume dir (`/persist/paperless/consume`).
Paperless is the search/index layer over the drive: the drive stays the
canonical store, paperless keeps a full-text-searchable copy. Four
deliberate semantics:

- **Copy-only, never delete** — paperless's consume dir deletes what it
  ingests; deleting from a synced folder would propagate to the drive.
  The drive keeps the original; paperless keeps its archive copy.
- **Never resurrect** — a persisted done-list
  (`/persist/var/lib/drive-ingest/paperless-done`) records every staged
  *relative path*, so a consumed file is never re-staged.
- **Duplicates absorbed** — paperless runs with
  `PAPERLESS_CONSUMER_DELETE_DUPLICATES=true`: renaming or moving a file
  re-stages it, but its MD5 already exists, so it is silently discarded
  instead of retrying forever. To force a true re-ingest: delete the doc
  in paperless, **empty paperless's trash** (frees the MD5), then rename
  the file on the drive.
- **Location → tags** — staging preserves the mirror-relative path and
  paperless consumes recursively with `SUBDIRS_AS_TAGS`, so
  `20_GUILLAUME_FR/40_BANK/x.pdf` arrives tagged `20_GUILLAUME_FR` +
  `40_BANK`. Tags do not follow later moves on the drive (the duplicate
  is discarded); delete + re-ingest to retag.

Watched: every mirror area by default. Excluded: `80_PHOTOS` (immich),
`81_VIDEO` (jellyfin), `82_GAMES` (screenshots/game data), `83_BOOKS`
(bookorbit), `84_NOTES` (the Obsidian vault), `85_MAIL` (mail state),
`00_IN_PROGRESS` (transient), any dot dir. A new drive area is watched
automatically — add future app areas to the prune list in
[drive-ingest.nix](../modules/server/drive-ingest.nix). Only paperless
formats are staged (pdf, png, jpg, jpeg, tif, tiff, webp, gif) — docx/md
etc. can't be consumed and are never staged.

## Phone photos — the upload library is retired (2026-12-17)

Decision (TODO backup item): immich is a **view** of the drive, never an
owner of originals. The one exception — the mobile app's auto-upload
library (`/persist/immich/library/upload`, 630 files / 2.0G,
restic-only) — is retired: the Filen phone app's camera backup becomes
the arrival path, exactly like every other drive area. No `.nix`
changed; this is a pipeline decision plus a one-time migration.

```
phone camera → Filen app camera backup → 80_PHOTOS/DCIM → mirror →
immich external-library import
```

`80_PHOTOS/DCIM` is flat camera filenames (`IMG_…`, `VID_…`) — the
existing convention, so the backup drops straight in. Deletion semantics
inherit the library design: delete on the drive → the asset goes offline
on the next scan; delete in immich → nothing (the drive is canonical).

**The library watch is load-bearing now** — without it, phone photos
appear in immich only on manual scans. Enable it once (UI: Libraries →
the external library → enable watch; scripted: the library update API);
inotify reaches the container through the ro binds (same inodes). On the
phone: Filen camera backup on, immich app auto-upload off (the app
keeps its viewer role).

### Migration of the 630 existing uploads (2.0G)

Chosen path: **the Filen app does it** — the first camera backup uploads
the existing roll, which contains the same photos, so no export job is
needed.

1. Enable the library watch (above); phone: camera backup on, immich
   auto-upload off.
2. Let the roll arrive in `80_PHOTOS/DCIM` (mirror + cloud) and import
   via the watch; spot-check a few photos in the timeline.
3. Delete the 630 upload-library copies in immich — they are now
   duplicates of the external imports (select-all of the upload library
   in the app, or `DELETE /api/assets` with the non-external asset IDs),
   then **empty the trash** so the originals leave
   `/persist/immich/library/upload`. The upload dir ends empty; immich
   owns nothing.
4. Verify: timeline continuous (same photos, now external), the upload
   dir is empty, the restic set is unchanged (the upload tree simply
   drains to zero).

Fallback if the Filen app only backs up *new* media: a one-time API
export session (enumerate non-external assets → download originals →
upload to `80_PHOTOS/DCIM`) — a throwaway script, deliberately not kept
in the repo.

## Post-switch notes (2026-12-13)

- **immich**: the external library's *content* moved from the old
  `/media/pictures` layout to the JD tree (`80_PHOTOS` has the reorganized
  canonical: `DCIM/`, `drone/`, `library/`, `Marriage/`, …). Old asset
  paths vanish → the assets go **offline**; the new paths import on the
  next scan. Albums referencing old external assets may need re-adding.
  **v3 note (2026-12-17)**: the old "Library → remove offline assets"
  button is GONE in v3.1.0 — the ~9.1k old-path ghosts (8,613 Pictures +
  536 Videos) are offline (= invisible in the timeline, excluded from
  search) and carry no removal API; they only inflate library
  statistics. Harmless; re-check on the next immich bump.
  **Freeze aftermath — repaired 2026-12-17**: freeze #2 (incident below)
  died mid-processing of the W2 import batch: postgres kept the 10,156
  new-path asset rows, but the redis-backed per-asset job queues lost
  their backlog, leaving 10,171 of 13,230 timeline assets half-processed
  (thumbhash NULL, no exif dimensions). immich v3's timeline bucket
  listing EXCLUDES such assets — whole months vanished from the UI (Nov
  65/65, Oct 170/220, Dec 12/13, sprinkles in every era) while every
  scan reports "0 to import" because the rows exist. The job `start`
  command no-ops (empty queue, no re-enumeration). Repair is surgical
  via API: enumerate the timeline assets (paged metadata search per
  bucket), then `POST /api/assets/jobs` with `refresh-metadata` +
  `regenerate-thumbnail` for the thumbless ones (500-ID chunks — the
  offline ghosts are excluded by construction). Assets re-enter the
  timeline progressively as their thumbnails land. If months ever go
  blank again after a crash: check `/api/timeline/bucket` item counts
  against `/api/timeline/buckets` counts first — items < count means
  half-processed assets, not missing files.
  **Enable the library watch** for near-real-time ingest — inotify
  reaches the container through the read-only binds (same inodes), so
  new mirror files import without manual scans.
  **Incident 2026-12-13 (×2)**: the re-scan froze the whole box both times
  it was attempted — at immich-ML's first CUDA inference, services died
  progressively (journald → sshd → monitoring) while every host metric
  stayed healthy; management-path nvidia-smi kept answering while compute
  wedged. Not resource exhaustion (cgroup caps were live the second time
  and did not help). Resolution (user decision): **immich-ML gets the GPU
  exclusively** — every other CUDA client is off boot autostart (llama,
  speaches; open-webui too, since it hard-Requires llama +
  speaches).
  **Outcome (2026-12-13 14:30)**: with ML the sole CUDA process, the full
  re-scan + ML/thumbnail batch completed cleanly on GPU (~10 min, VRAM
  peak 9.1G, zero watchdog gaps) — multi-process CUDA contention was the
  freeze trigger; the exclusivity design is the keeper.
  **Enforced 2026-12-14** (`modules/server/ai-stack.nix`): the
  exclusivity is now a systemd invariant instead of operator discipline
  — `ai-stack.target` and immich-ML `Conflicts` each other, so ML and
  any other CUDA client can never be resident at once. The AI stack
  takes the GPU over on demand: `sudo systemctl start ai-stack` (ML
  stops first). `sudo systemctl stop ai-stack` tears the stack down and
  `immich-ml-restore.timer` restores ML within a minute, gated on the
  GPU actually being idle (`nvidia-smi` compute-apps check — the
  automated successor of the "VRAM must show ~0" rule). Boot default and
  reboot both return to immich-ML.
- **jellyfin**: check its library paths — they must exist under the new
  `/media/videos` content (e.g. point a library at `/media/videos` itself
  rather than a subdir that only existed in the old tree).
- **bookorbit**: `/books` now shows the drive's `83_BOOKS` layout
  (`Dev/`, `Fiction/`, loose files) — the migrated book library included.
- **`/media` retired (2026-12-17)**: paperless's originals + consume moved
  to `/persist/paperless/{media/documents/originals,consume}` (restic
  covers them), jellyfin's empty `/media/music` mount and Music library
  were dropped. The audit-covered duplicates (`/media/pictures`,
  `/media/videos`, `/media/documents/books`) were deleted after
  re-verification — runbook below. `/media` now holds only `/media/ai`
  (llama weights, `llama/users.nix` owns its layout).
- **Backup interaction**: the mirror stays excluded from the server
  restic job (decision 2026-12-13) — its *versioned* copy rides the xps
  job ([restic-backup.md](restic-backup.md)), whose LAN repo physically
  lives on this server's HDD, so point-in-time recovery of the library
  is already local. The server job keeps covering the app state.

## Operations

```bash
systemctl list-timers paperless-drive-ingest*   # staging cadence
systemctl start paperless-drive-ingest          # run now
findmnt /srv/sync/80_PHOTOS                     # bind views healthy
journalctl -u paperless-drive-ingest -n 20       # what was staged
```

## `/media` retirement — maintenance runbook (2026-12-17)

One window, sudo required. The config side is the `vibe/retire-media`
branch; this is the live half.

1. **Quiesce paperless** so no originals arrive mid-migration:
   `sudo systemctl stop paperless-drive-ingest.timer paperless.service`
2. **Migrate the 21 originals** (45M) off `/media`:
   `sudo cp -a /media/documents/archive/. /persist/paperless/media/documents/originals/`
   then verify — `sudo diff -r /media/documents/archive /persist/paperless/media/documents/originals`
   must be empty and the file count 21. (Both trees are `paperless:media`;
   `cp -a` preserves it. The in-container path is unchanged, and the DB
   stores no absolute paths, so paperless sees nothing but its own files.)
3. **Switch**: `make server-switch` from the `vibe/retire-media` checkout
   (the Makefile deploys the flake of the directory you run it in) —
   jellyfin starts without the music bind; the staging job now targets
   `/persist/paperless/consume`. A hand-stopped unit stays stopped
   through a switch, so restart paperless explicitly:
   `ssh -t server sudo systemctl start paperless.service`
4. **Migrate the done-list keys** (basename → relative path, so already
   consumed `00_INBOX/paperless` files are not re-staged):
   `ssh -t server sudo sed -i 's#^#00_INBOX/paperless/#' /persist/var/lib/drive-ingest/paperless-done`
   (only run once, before the timer's next run), then
   `ssh -t server sudo systemctl start paperless-drive-ingest.timer`.
5. **Bulk ingest** — the first run stages the whole document corpus
   (~320 files / ~650M across the JD areas; app areas excluded).
   Expect **2–4 h of CPU OCR**; monitor the paperless task queue / load.
   Already-indexed files (the 10 migrated originals, the test doc) are
   absorbed as MD5 duplicates and discarded.
6. **Verify**: open an existing doc in the paperless UI (original serves
   from the new path); confirm a freshly-ingested doc carries its JD
   tags; in jellyfin delete the now-empty Music library (UI: Libraries)
   and check the Videos library still plays.
7. **Re-verify the duplicates, then delete** (~82G freed; both `sudo`):
   spot-check twins first —
   `sudo find /media/pictures -type f | head -3` vs the same paths under
   `~/Sync/80_PHOTOS` (sha256sum both sides; the 2026-12-13 audit already
   sha256-verified both trees, this re-checks nothing changed since) —
   then
   `sudo rm -rf /media/pictures /media/videos /media/documents`
   `/media` keeps only `/media/ai` (llama weights). The next restic run
   grows by the paperless originals + OCR archive versions (~1–1.3G
   logical), already inside the `/persist` set.
