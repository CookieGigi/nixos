# Jellyfin

The server runs the official Jellyfin image as a Podman Quadlet, configured in
`modules/server/containers/jellyfin/`.

## First setup

Open `https://jellyfin.cookiegigi.com` after deployment and complete the setup
wizard immediately to create the administrator account. Blocky provides DNS
and Caddy terminates HTTPS, proxying over Jellyfin's private container network.
Port 8096 is not published directly on the LAN.

Add video libraries using paths under `/media/videos` — the in-container name
of the read-only bind of the drive's `81_VIDEO` mirror area
([drive-ingest.md](drive-ingest.md)). There is no music library: `/media/music`
was empty and the mount + library were dropped in the 2026-12-17 `/media`
retirement. If music ever lands on the drive, add a mirror bind (like
`/srv/sync/83_BOOKS`) and recreate the library then. Metadata stays in
Jellyfin's configuration directory rather than beside media files.

In Dashboard > Networking, configure Known Proxies with Caddy's address on the
Jellyfin network before relying on forwarded client addresses or local/remote
access rules. Do not trust the whole LAN. The address is dynamically allocated;
verify it again if that network is recreated.

## Storage

| Host path | Purpose | Access |
| --- | --- | --- |
| `/persist/jellyfin/config` | Database, settings and metadata | Read/write |
| `/persist/jellyfin/cache` | Cache and default transcoding workspace | Read/write |
| `/srv/sync/81_VIDEO` (in-container `/media/videos`) | Video libraries — read-only bind of the drive mirror | Read-only |

Jellyfin runs as UID 407 with the shared media group (GID 200). Back up the
configuration directory and media separately; no backup job is added here.
Monitor cache space when transcoding large files.

## Operations

```sh
sudo systemctl status jellyfin
sudo journalctl -u jellyfin -f
```

GPU passthrough, hardware transcoding, DLNA and UDP client discovery are not
enabled. Clients can connect using the HTTPS URL; transcoding uses the CPU.
The image follows the upstream `latest` tag. Review migration notes and back
up configuration before updating it.
