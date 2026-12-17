# Paperless-ngx

The server runs Paperless-ngx, PostgreSQL 18, and Valkey 9 as Podman Quadlets.
The module lives in `modules/server/containers/paperless/`.

## Access

- URL: `https://paperless.cookiegigi.com` (Blocky DNS and Caddy HTTPS).
- The application is published on `192.168.1.49:8000`; the database and broker
  have no published ports.
- On first access, create the administrator account through the web interface.
  Complete this immediately after deployment, before giving others access.
- OCR uses French and English; the timezone is `Europe/Paris`.

## Storage

| Host path | Purpose |
| --- | --- |
| `/persist/paperless/media/documents/originals` | Paperless-managed original documents |
| `/persist/paperless/consume` | Import queue (fed by the drive-ingest staging job); successfully imported files are removed |
| `/persist/paperless/data` | Application state and search index |
| `/persist/paperless/media` | Generated archive PDFs and thumbnails |
| `/persist/paperless/export` | Destination for manual document exports |
| `/persist/paperless/postgres` | PostgreSQL database |
| `/persist/paperless/broker` | Valkey persistence |

Everything lives under `/persist` (originals left `/media/documents/archive`
in the 2026-12-17 retirement), so the weekly server restic job covers
originals, archive versions, index, and database as ordinary app state.

Document ingest is drive-first ([drive-ingest.md](drive-ingest.md)): the
`paperless-drive-ingest` staging job copies settled document-format files
from the whole `~/Sync` mirror (except the app-owned JD areas) into the
consume dir with the mirror-relative path preserved — recursive consume +
`SUBDIRS_AS_TAGS` turn the JD location into tags. The drive keeps every
source file; paperless's copies are its index. UI uploads still work, but
their originals never touch the drive (restic-only). To force a re-ingest,
delete the doc in paperless, empty its trash, then rename the file on the
drive. Application, database, and broker processes use dedicated UIDs 404,
405, and 406; the `media` group can write the consume dir.

## Secrets

`secrets/paperless.yaml` contains a generated database password and application
secret key, encrypted for the existing SOPS recipients. Runtime environment
files are rendered by sops-nix with mode `0400`; secrets are not in the Nix store.

Edit the encrypted file using the existing helper:

```sh
nix run .#edit-secrets -- secrets/paperless.yaml
```

Changing the database secret does not change the password in an initialized
PostgreSQL database: coordinate password rotation with a database password
change. Keep the application secret key stable and backed up.

## Operations

```sh
sudo systemctl status paperless paperless-db paperless-broker
sudo journalctl -u paperless -f
```

Office document conversion via Tika/Gotenberg is not enabled. The application
uses the upstream `latest` image, while PostgreSQL and Valkey are pinned to
major versions. Review upstream migration notes before updating images.
