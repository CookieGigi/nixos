# wger on the server

wger runs at `https://wger.cookiegigi.com` on the LAN/VPN and through the
Cloudflare Tunnel. Caddy serves `/static/` and `/media/` directly and proxies
all other requests to the web container. PostgreSQL and Valkey are not
published to the host. This setup includes a Celery worker and beat for
background jobs, but does not include PowerSync; mobile offline synchronization
will not work.

Data lives on the persistent NVMe at `/persist/wger/`: `postgres/`, `redis/`,
`media/`, `static/`, and `beat/`. Back up `postgres/` and `media/` together.
The `wger-secret` unit generates `/persist/wger/db.env` and `app.env` on the
first start. Keep these files private and backed up; do not remove `db.env`
while the database exists. The secrets are never placed in the Nix store.

After deploying on the server, check the units with
`systemctl status wger-db wger-cache wger wger-worker wger-beat caddy`.
The upstream bootstrap creates the `admin` account with password `adminadmin`.
**Change this password immediately at first login**, before enabling the tunnel
hostname. Registration is disabled by default in this setup. Public access
relies on wger's native login, not Authelia or Cloudflare Access; use a unique
strong password. See [Cloudflare Tunnel](cloudflare-tunnel.md) for the dashboard
hostname, verified TLS origin settings, and checks.

The upstream production image is pinned to `wger/server:2.7.0`. Changing this
tag may run database migrations; take a database backup first. Quadlet units
generated at runtime may need a manual restart after a configuration switch.
