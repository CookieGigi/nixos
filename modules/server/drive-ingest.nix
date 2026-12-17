{pkgs, ...}: let
  # ── Drive-first ingest (docs/drive-ingest.md) ────────────────────────
  # The Filen drive is the canonical library; the daemon-maintained
  # mirror ~/Sync (home: programs/filen-sync.nix) is what the apps read:
  # anything added to the drive lands in the mirror within minutes and
  # the apps pick it up. The mirror lives under the 700 home dir, so
  # the JD areas the containers need are bind-mounted into /srv/sync/* —
  # same inodes (daemon writes and inotify reach the containers live),
  # root-owned parents, the home itself stays closed. `ro` on the binds:
  # nothing may ever write the mirror except the daemon.
  mirror = "/persist/home/cookiegigi/Sync";

  # Whole-tree staging into paperless (decision 2026-12-17): paperless is
  # the search/index layer over the drive — every document-format file in
  # the JD tree (except the areas owned by other apps) is staged into the
  # consume dir, so paperless gets a full-text-searchable copy while the
  # drive stays the canonical store. Three deliberate semantics:
  #
  # - **Copy-only, never delete** — paperless's consume dir DELETES what
  #   it ingests (and its `originals` are its own copy); pointing it (or
  #   an rsync-style job) at a synced folder would propagate that
  #   deletion back to the drive. The drive keeps the original forever.
  # - **Never resurrect** — a persisted done-list
  #   (/persist/var/lib/drive-ingest/paperless-done) records every staged
  #   *relative path*, so a consumed file is never re-staged. A plain
  #   rename/move re-stages the file, but paperless's MD5 duplicate
  #   detection (PAPERLESS_CONSUMER_DELETE_DUPLICATES) silently absorbs
  #   it — the doc is already indexed. To force a true re-ingest after
  #   deleting a doc in paperless: empty paperless's trash first (frees
  #   the MD5), then rename the file on the drive.
  # - **Path-preserving, location → tags** — files land in the consume
  #   dir under their mirror-relative path and paperless runs with
  #   PAPERLESS_CONSUMER_RECURSIVE + SUBDIRS_AS_TAGS, so the JD location
  #   (`20_GUILLAUME_FR/40_BANK/...`) becomes tags automatically.
  #
  # Area exclusions: the JD areas owned by other apps (immich: 80_PHOTOS,
  # jellyfin: 81_VIDEO, 83_BOOKS: bookorbit, 84_NOTES: the Obsidian vault,
  # 85_MAIL: mail state, 82_GAMES: game data/screenshots) plus transient
  # 00_IN_PROGRESS and any dot dir. A NEW drive area is watched by
  # default — add app areas to the prune list here.
  #
  # Format whitelist: paperless-ngx consumes PDF + raster images only
  # (pdf png jpg jpeg tif tiff webp gif); everything else (docx, md, …)
  # is never staged, so it can't choke the consume loop.
  #
  # Only settled files (-mmin +5) are taken, so a partially-downloaded
  # mirror copy is never consumed.
  ingestScript = pkgs.writeShellScript "paperless-drive-ingest" ''
    set -u
    SRC="${mirror}"
    DST="/persist/paperless/consume"
    STATE="/persist/var/lib/drive-ingest/paperless-done"
    [ -d "$SRC" ] || exit 0
    install -d -o paperless -g media -m 2770 "$DST"
    find "$SRC" \
      -type d \( -name ".*" \
        -o -path "$SRC/80_PHOTOS" -o -path "$SRC/81_VIDEO" \
        -o -path "$SRC/82_GAMES" -o -path "$SRC/83_BOOKS" \
        -o -path "$SRC/84_NOTES" -o -path "$SRC/85_MAIL" \
        -o -path "$SRC/00_IN_PROGRESS" \) -prune \
      -o -type f ! -name ".*" \
      \( -iname "*.pdf" -o -iname "*.png" -o -iname "*.jpg" \
        -o -iname "*.jpeg" -o -iname "*.tif" -o -iname "*.tiff" \
        -o -iname "*.webp" -o -iname "*.gif" \) \
      -mmin +5 -print0 | while IFS= read -rd "" f; do
      rel=''${f#"$SRC"/}
      grep -qxF "$rel" "$STATE" 2>/dev/null && continue
      install -d -o paperless -g media -m 2770 "$(dirname "$DST/$rel")"
      if cp -a "$f" "$DST/$rel" && chown paperless:media "$DST/$rel"; then
        printf '%s\n' "$rel" >> "$STATE"
        echo "drive-ingest: staged $rel for paperless"
      fi
    done
    exit 0
  '';
in {
  # Permission-neutral, read-only views of the mirror for the containers
  # (in-container paths stay what the apps already know: /media/pictures,
  # /media/videos, /books — zero app re-configuration).
  fileSystems = {
    "/srv/sync/80_PHOTOS" = {
      device = "${mirror}/80_PHOTOS";
      fsType = "none";
      options = ["bind" "ro" "x-systemd.requires=/persist"];
    };

    "/srv/sync/81_VIDEO" = {
      device = "${mirror}/81_VIDEO";
      fsType = "none";
      options = ["bind" "ro" "x-systemd.requires=/persist"];
    };

    "/srv/sync/83_BOOKS" = {
      device = "${mirror}/83_BOOKS";
      fsType = "none";
      options = ["bind" "ro" "x-systemd.requires=/persist"];
    };
  };

  systemd = {
    # Done-list state: inside /persist, so it rides the restic job too.
    tmpfiles.rules = [
      "d /persist/var/lib/drive-ingest 0700 root root -"
    ];

    services.paperless-drive-ingest = {
      description = "Stage new drive documents (whole JD tree) into the paperless consume dir";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = ingestScript;
      };
    };

    timers.paperless-drive-ingest = {
      description = "Drive → paperless consume staging (docs/drive-ingest.md)";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "5min";
      };
    };
  };
}
