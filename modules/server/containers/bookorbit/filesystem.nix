_: {
  # Ownership of these dirs is owned by tmpfiles — the one-time chown -R
  # activation script that used to run here was removed 2026-12-17 (its
  # migration completed long ago; see the hygiene TODO item). The books
  # library reads the /srv/sync/83_BOOKS bind (drive-first ingest); the
  # old /media/documents/books tmpfiles rule died with /media.
  systemd.tmpfiles.rules = [
    "d /persist/bookorbit/app      0750 bookorbit media -"
    "d /persist/bookorbit/postgres 0700 999 999 -"
  ];
}
