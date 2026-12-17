_: {
  # ===========================================================================
  # Shared Media Group
  # ===========================================================================
  # Media-consuming services are in the `media` group so they can read the
  # service data dirs that sit under /persist (paperless consume/export,
  # bookorbit app). The drive library itself is read through the
  # world-readable /srv/sync/* bind views (drive-ingest.nix).
  # ===========================================================================

  users = {
    groups = {
      media = {
        gid = 200;
        members = ["cookiegigi" "immich"];
      };
    };
  };

  # ===========================================================================
  # Directory Layout with Correct Ownership
  # ===========================================================================
  # /media  — HDD AI-weights tier (/media/ai, llama models — layout owned
  #           by llama/users.nix). The media library itself lives on the
  #           Filen drive; apps read the ~/Sync mirror via /srv/sync/*.
  #           Retired 2026-12-17 (docs/drive-ingest.md): pictures, videos,
  #           music and documents left the tree.
  # /backup — cold tier, snapshots.
  # /data   — hot tier, working space.
  # /persist — hot tier, app data owned by the respective service user.
  # ===========================================================================

  systemd.tmpfiles.rules = [
    # -------------------------------------------------------------------------
    # HDD /backup — cold tier
    # -------------------------------------------------------------------------
    "d /backup/media-snapshots   0755 root root -"

    # -------------------------------------------------------------------------
    # HDD /downloads — transient tier
    # -------------------------------------------------------------------------
    "d /downloads                2775 root media -"

    # -------------------------------------------------------------------------
    # NVMe /data — hot tier
    # -------------------------------------------------------------------------
    "d /data/cache               0755 root root -"
    "d /data/hot-media           2775 root media -"
    "d /data/working             0755 root root -"
    "d /data/working/ingest      2775 root media -"

    # -------------------------------------------------------------------------
    # NVMe /persist — app data, owned by service users
    # -------------------------------------------------------------------------

    # Backup tooling state
    "d /persist/backups/snapshot-timestamps 0755 root root -"
  ];
}
