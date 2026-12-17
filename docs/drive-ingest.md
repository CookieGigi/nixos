# Drive-first ingest — the Filen drive is the library

The drive (see [filen.md](filen.md)) is the canonical tree; the server's
`~/Sync` mirror is what the apps read. Anything added to the drive lands in
the mirror within minutes, and the apps pick it up — no manual `/media`
ingest step anymore. Wiring: [drive-ingest.nix](../modules/server/drive-ingest.nix)
+ the container mounts.

## What reads what

| App | Mount (`/srv/sync/*` bind view of the mirror) | In-container path (unchanged) | New content appears |
|-----|---------------------------------------------|-------------------------------|---------------------|
| immich external library | `~/Sync/80_PHOTOS`, `81_VIDEO` | `/media/pictures`, `/media/videos` | on library scan (enable the library's watch for near-real-time) |
| jellyfin | `~/Sync/81_VIDEO` | `/media/videos` | on library scan |
| bookorbit | `~/Sync/83_BOOKS` | `/books` | on app scan |
| paperless | staged from `~/Sync/00_INBOX/paperless` | consume dir (unchanged) | ≤ 5 min (copy-job timer) |

The `/srv/sync/*` paths are **read-only bind mounts** of the mirror's JD
areas: the mirror lives under the 700 home dir, so the binds expose exactly
those trees through root-owned parents without opening the home. Same
inodes as `~/Sync`, so daemon writes and inotify reach the containers live.
Nothing but the filen daemon may ever write the mirror.

## The paperless staging job

`paperless-drive-ingest` (5-min timer): copies settled files (mtime ≥ 5 min,
so a partially-synced mirror copy is never consumed) from
`~/Sync/00_INBOX/paperless` into the consume dir. Two deliberate semantics:

- **Copy-only, never delete** — paperless's consume dir deletes what it
  ingests; deleting from a synced folder would propagate to the drive.
  The drive keeps the original; paperless keeps its archive copy.
- **Never resurrect** — a persisted done-list
  (`/persist/var/lib/drive-ingest/paperless-done`) records every staged
  filename, so a consumed file is never re-staged. Rename the file in the
  drive to ingest it again.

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
- **Not repointed yet** (deliberate): jellyfin `/media/music` (no music
  area in the drive yet), paperless's archive-originals mount. Both are
  `/media` leftovers handled by the (pending, separate) `/media`
  retirement.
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
