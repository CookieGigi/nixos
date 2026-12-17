_: {
  # Ownership of these dirs (and their contents, which the app writes as
  # its own user) is owned by tmpfiles — the one-time chown -R activation
  # script that used to run here was removed 2026-12-17 (its migration
  # completed long ago; see the hygiene TODO item).
  systemd.tmpfiles.rules = [
    "d /persist/paperless/data                      0750 paperless media -"
    "d /persist/paperless/media                     0750 paperless media -"
    "d /persist/paperless/media/documents           0750 paperless media -"
    "d /persist/paperless/media/documents/originals 0750 paperless media -"
    "d /persist/paperless/export                    2770 paperless media -"
    "d /persist/paperless/consume                   2770 paperless media -"
    "d /persist/paperless/postgres                  0700 paperless-db paperless-db -"
    "d /persist/paperless/broker                    0700 paperless-broker paperless-broker -"
  ];
}
