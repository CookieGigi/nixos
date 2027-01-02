# BookOrbit PostgreSQL collation repair

Runbook for the `bookorbit-db` collation version mismatch flagged by
BookOrbit 3.13+ (`[database.collation] stored="2.36" actual="2.41"` in the
app journal, plus a warning banner for admins in the web UI). Needed
2027-01-02 after the 3.14.0 upgrade surfaced it: the database was initialized
under Bookworm glibc 2.36, while the pinned `pgvector/pgvector:1.0.0-pg18`
image is Trixie-based (glibc 2.41). A versioned image tag alone does not
prevent this — the image content had changed underneath the data before the
pin was set. Until repaired, search and sort results can be incorrect.

Upstream reference: `docs/POSTGRES_COLLATION.md` in
<https://github.com/bookorbit/bookorbit>. The same check applies to
`paperless-db` (`postgres:18.7`) on any future image bump.

## Check

```sh
sudo podman exec bookorbit-db psql -X -U bookorbit -d bookorbit \
  -c "SELECT datname, datcollversion AS stored, pg_database_collation_actual_version(oid) AS actual FROM pg_database WHERE datname = current_database();"
```

If `stored` equals `actual`, nothing to do. Also check the other databases in
the cluster (`postgres`, `template1` — a stale `template1` blocks new
database creation): same query without the `WHERE` clause.

## Repair

Stop on any error. Reindex first; refresh the recorded version only after
the reindex succeeds — refreshing alone hides the warning without rebuilding
anything.

```sh
# 1. Stop the app; leave the database running.
sudo systemctl stop bookorbit

# 2. Backup and verify it (umask keeps the dump private).
umask 077
sudo podman exec bookorbit-db pg_dump -U bookorbit -d bookorbit -Fc > ~/bookorbit-before-reindex.dump
ls -l ~/bookorbit-before-reindex.dump     # must be non-zero
sudo podman exec -i bookorbit-db pg_restore --list < ~/bookorbit-before-reindex.dump | head

# 3. Rebuild the indexes.
sudo podman exec bookorbit-db psql -X -v ON_ERROR_STOP=1 -U bookorbit -d bookorbit \
  -c "REINDEX DATABASE bookorbit;"

# 4. Only after the reindex succeeds, refresh the recorded version.
sudo podman exec bookorbit-db psql -X -v ON_ERROR_STOP=1 -U bookorbit -d bookorbit \
  -c "ALTER DATABASE bookorbit REFRESH COLLATION VERSION;"

# 5. Verify: stored must equal actual (2.41 after the 2027-01-02 repair),
#    and the WARNING on connect must be gone.
sudo podman exec bookorbit-db psql -X -U bookorbit -d bookorbit \
  -c "SELECT datcollversion AS stored, pg_database_collation_actual_version(oid) AS actual FROM pg_database WHERE datname = current_database();"

sudo systemctl start bookorbit
```

## Podman/psql gotchas (learned 2027-01-02)

- `podman exec` drops stdin unless `-i` is passed: `pg_restore --list < file`
  without `-i` reads 0 bytes and fails with "input file is too short" even
  when the dump is fine. stdout (`pg_dump > file`) forwards without `-i`.
- `psql -c` cannot mix SQL with backslash commands (`\gexec`): the whole
  string goes to the server as SQL and fails with `syntax error at or near
  "\"`. Use plain SQL with the known database name, or pipe a heredoc via
  `podman exec -i ... psql` as the upstream doc does.
