{pkgs, ...}: let
  # ── Drive-first ingest (docs/drive-ingest.md) ────────────────────────
  # The Filen drive is the canonical library; the daemon-maintained
  # mirror ~/Sync (home: programs/filen-sync.nix) is what the apps read:
  # anything added to the drive lands in the mirror within minutes and
  # the apps pick it up. The mirror lives under the 700 home dir, so the
  # JD areas the containers need are bind-mounted into /srv/sync/* —
  # same inodes (daemon writes and inotify reach the containers live),
  # root-owned parents, the home itself stays closed. `ro` on the binds:
  # nothing may ever write the mirror except the daemon.
  mirror = "/persist/home/cookiegigi/Sync";

  # Paperless's consume dir DELETES what it ingests — pointing it (or
  # an rsync-style job) at a synced folder would propagate that deletion
  # back to the drive. So: copy-only, and a persisted done-list so a
  # file paperless already consumed is never re-staged. Rename a file
  # in the drive to ingest it again. Only settled files (-mmin +5) are
  # taken, so a partially-downloaded mirror copy is never consumed.
  ingestScript = pkgs.writeShellScript "paperless-drive-ingest" ''
    set -u
    SRC="${mirror}/00_INBOX/paperless"
    DST="/media/documents/inbox"
    STATE="/persist/var/lib/drive-ingest/paperless-done"
    [ -d "$SRC" ] || exit 0
    mkdir -p "$DST"
    find "$SRC" -type f -mmin +5 | while IFS= read -r f; do
      name=$(basename "$f")
      grep -qxF "$name" "$STATE" 2>/dev/null && continue
      if cp -a "$f" "$DST/$name"; then
        printf '%s\n' "$name" >> "$STATE"
        echo "drive-ingest: staged $name for paperless"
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
      description = "Stage new drive documents (00_INBOX/paperless) into the paperless consume dir";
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
