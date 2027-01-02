# BookOrbit library automation — manual settings, not declarative

The per-library automation toggles (Settings > Libraries > edit library:
**Watch folders**, **Scheduled scan**, **Write to file**, **Rename files**)
are manual UI settings. They cannot be enforced from this repo: upstream
3.14.0 exposes no env var or config file for them (verified 2027-01-02
against `server/src/config/env.validation.ts` in
<https://github.com/bookorbit/bookorbit> — the only library-related
variable is `LIBRARY_BROWSE_ROOT`, already set in `container.nix`).

Each toggle is a per-library column in PostgreSQL (`libraries.watch` for
watch folders; API fields `watch`, `autoScanCronExpression`,
`fileWriteEnabled`, `fileRenameEnabled` in
`server/src/modules/library/dto/`), so the state persists in
`/persist/bookorbit/postgres` across reboots and rebuilds. Set once in the
UI and it stays set — nothing in a `nixos-rebuild` resets it.

Current state (2027-01-02): the `Cencurut` library (`/books`) has **Watch
folders ON**, enabled manually in the UI. New books arriving via the drive
mirror appear on filesystem events instead of only on manual scan. The
`/books` bind is `:ro` — watching still works (the filen daemon writes the
mirror on the host; same inodes, so inotify reaches the container, see
[drive-ingest.md](../../../../docs/drive-ingest.md)) — but **Write to
file** / **Rename files** cannot work on a read-only mount; keep them
paired with the app's "Read-only library" setting (see the `container.nix`
mount comment).

If declarative enforcement is ever wanted, the supported path is the REST
API: `PATCH /api/v1/libraries/:id` with body `{"watch": true}`, guarded by
the `ManageLibraries` permission (library-scoped API key) — e.g. from a
systemd oneshot ordered after `bookorbit.service`; the watcher starts
immediately on update. Direct SQL (`UPDATE libraries SET watch = true ...`)
plus an app restart also works (the watcher reads the flag at bootstrap,
`FileWatcherService.onApplicationBootstrap`) but bypasses app logic — not
recommended.
