## quickshell
- [ ] Popup add scroll
- [ ] replace popup visibilty by loader
- [ ] Popup wifi

## Quadlet-nix migration

Docling is migrated and working. Keep the remaining raw networks in place while
moving containers: quadlet-nix containers can reference raw `.network` files.
Migrate one service or stack per deployment; leave DNS, registry, Caddy, and
shared-network changes for separate maintenance windows.

### 1. Simple consumers (server)

- [x] Migrate OpenFoodFacts MCP; verify its health notification and Open WebUI/Hermes access.
- [x] Migrate SearXNG; preserve `searxng-secret.service` and check search clients.
- [x] Migrate Jellyfin; check media mounts and proxy access.

### 2. Connected services (server)

- [x] Migrate Signal CLI container; leave `signal-cli.network` raw and verify Hermes connectivity.
- [x] Migrate Hermes; preserve both networks, llama dependency, secrets, and pre-start setup.
- [x] Migrate Speaches; preserve GPU/model storage and the model-download service.
- [x] Migrate Open WebUI; check dependencies on llama, Speaches/model download, SearXNG, Docling, and its secret service.

### 3. Application stacks (server)

- [ ] Migrate BookOrbit DB and app; preserve secret env files and DB health wait.
- [ ] Migrate Paperless DB, broker, and app; preserve secrets, health waits, and media mounts.
- [ ] Migrate FileFlows container; preserve GPU, data mounts, and proxy access.
- [ ] Migrate wger DB, cache, app, worker, and beat; preserve secret creation, UID/GID maps, health waits, and worker ordering.

### 4. High-impact apps (server)

- [ ] Migrate Home Assistant container; preserve host networking and its separate raw proxy bridge for Caddy/Grafana.
- [ ] Migrate Immich Redis, DB, ML, and server; preserve both raw networks, SOPS config preparation, health checks, and GPU access.
- [ ] Migrate Authelia container; preserve secret mounts and test login/forward-auth across dependent apps.

### 5. Infrastructure (server)

- [ ] Migrate Blocky container in a maintenance window; verify host DNS and TCP/UDP port 53.
- [ ] Migrate Zot container in a separate maintenance window; verify the local registry and Caddy image pulls.
- [ ] Migrate Caddy container last; preserve all ten network attachments, fixed Home Assistant proxy IP, published ports, Cloudflared access, and mounted state.

### 6. Networks (server)

- [ ] Decide whether converting the 16 raw server networks is worthwhile; keeping them raw is a valid endpoint.
- [ ] If converting, test a non-shared bridge first. Compare boot behavior: quadlet-nix defaults to autostart and removes managed networks on service stop.
- [ ] Convert remaining bridges one at a time, with shared Caddy-facing bridges last; verify Podman network names, isolation, fixed IPs, dependencies, and connected containers after each switch.

### Separate host (xps)

- [ ] Enable the quadlet-nix NixOS module on `xps` when ready to migrate ComfyUI.
- [ ] Migrate ComfyUI; preserve the model-download dependency, GPU, host networking, persistent paths, and server-only firewall access.

### Gate for every migration

- [ ] Remove only the matching raw Quadlet declaration; do not define the same file twice.
- [ ] Compare the evaluated generated Quadlet and systemd unit with the previous image, names, dependencies, ports, mounts, secrets, security settings, and restart behavior.
- [ ] Run `nix flake check --no-build`; deploy only after review, with the previous NixOS generation available for rollback.
- [ ] After deployment, check `systemctl status`, `journalctl`, health checks, network connectivity, and the user-facing endpoint before starting the next item.
