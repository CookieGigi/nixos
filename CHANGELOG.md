# Changelog

## 2027-01-02 — server: cloudflare tunnel → declarative locally-managed ingress

Tunnel migrated from dashboard-managed (token) to locally managed. Ingress
routes for auth/photo/bookorbit (→ `https://127.0.0.1:8443` with
`originServerName` per host, `http_status:404` catch-all) are now declared in
`modules/server/cloudflared.nix` and enforced by the flake — the dashboard can
no longer reroute them. New tunnel `homelab`
(`a267ae2d-cd47-45e7-8e3a-89e300558f19`), credentials via sops
(`cloudflared-tunnel-credentials`, LoadCredential; unit sandboxing unchanged,
`--no-autoupdate` kept). DNS CNAMEs remain dashboard-side. Verified 2027-01-02:
switch done, DNS records recreated via `cloudflared tunnel route dns`, old
dashboard-managed tunnel deleted, all three hostnames serving publicly. Two
operational lessons recorded: the old tunnel's control-plane routes kept
winning until it was deleted (edge 525 while the new connector's metrics
showed zero requests), and raw-quadlet units (caddy, authelia) need a manual
`systemctl daemon-reload && systemctl restart <unit>` after config changes —
they do not recreate on switch, unlike quadlet-nix units (bookorbit) which
auto-restart via their config-hash drop-in. Old token secret retired from
secrets.yaml the same day. Runbook: docs/cloudflare-tunnel.md.

## 2027-01-02 — server: bookorbit 3.12.0 → 3.14.0

App image bumped two upstream releases (3.13.0, 3.14.0); the database pin
(`pgvector/pgvector:1.0.0-pg18`) is unchanged — upstream states no PostgreSQL
upgrade is required for either release. The `/books` volume gains `:ro`,
matching the host's read-only bind of the sync mirror (drive-ingest.nix) and
the jellyfin/immich precedent.

Notable since 3.12.0: BnF metadata provider, CAWPILE ratings, magazines,
rebuilt dashboard/stats pages, Obsidian vault sync tool (3.13); Discover
suggestions + book requests, reading Timeline, KOReader offline + custom
headers, French story guides with build-hours scheduling, natural title
sorting (3.14). Both releases carry security fixes (3.14: SSRF, archive
bomb, path escape, OIDC administration, EPUB sandbox).

Feature enablement is app-side (Settings), not declared here. Read-aloud was
evaluated and rejected: publishing writes the generated EPUB into the book
folder, which is the read-only mirror. Notification channels
(ntfy/Apprise/…) arrive in the first release after 3.14.0 — revisit then.

Deployed 2027-01-02 via `make server-switch` and verified live (units active,
ExecStart shows 3.14.0 + `/books:ro`, app HTTP 200, update check current).
The new collation health check then flagged a real mismatch: the database was
initialized under Bookworm glibc 2.36 while the pinned `1.0.0-pg18` image is
Trixie-based (glibc 2.41) — the image had changed underneath the data before
the pin, so a versioned tag alone did not prevent drift. Repaired per
upstream docs/POSTGRES_COLLATION.md (verified backup, REINDEX DATABASE,
ALTER DATABASE … REFRESH COLLATION VERSION); the post-restart startup log
shows no warning. Runbook: docs/bookorbit-collation-repair.md. OIDC login via
Authelia verified the same day on web, mobile browser and the Android app
(native `bookorbit://oauth2-callback` registered in the Authelia client);
password login disabled (`DISABLE_LOCAL_AUTH=true`), so access is MFA-only.
Public exposure via the Cloudflare tunnel verified on mobile. Still open on
the app side: enable "Read-only library" in the library's File updates
settings.

## 2026-12-14 — server: AI stack re-enabled behind a GPU-ownership switch

The AI stack (llama + speaches + open-webui) stays off boot autostart —
immich-ML keeps the GPU at boot — but the 2026-12-13 manual exclusivity
procedure is now a single systemd-enforced switch
(`modules/server/ai-stack.nix`) instead of operator discipline:

- `sudo systemctl start ai-stack` — new target: stops immich-ML
  (`Conflicts` + `After`, so ML fully exits before any member initializes
  CUDA) and starts the whole stack.
- `sudo systemctl stop ai-stack` — tears the stack down (`PartOf`) and
  `immich-ml-restore.timer` restores immich-ML within a minute, gated on
  the GPU actually being idle (`nvidia-smi` compute-apps check, the
  automated successor of the "VRAM must show ~0" rule). Mask
  `immich-machine-learning` to keep ML off.
- immich-ML's quadlet unit gains `Conflicts=ai-stack.target` — the two
  GPU owners can never be resident at once, which is the exact freeze
  trigger from 2026-12-13. `systemctl start open-webui` keeps working as
  before (it still hard-Requires llama + speaches).
- Boot default unchanged (immich-ML owns the GPU; runtime switch only,
  a reboot returns to ML). One-line flip documented in the module for an
  AI-stack-at-boot default instead.

Resource ceilings, image pins and cgroup caps are untouched — the change
is orchestration only. Not yet deployed (pending `make server-switch`).

## 2026-12-13 — server: full service update (gen 282 → 284)

Update-all-services run on `hosts/server`: flake inputs bumped, every container
image pinned to an exact version, hermes + wger removed, and the podman
keep-id fallout fixed. Deployed live via `make server-switch` + reboot and
verified post-boot.

### System (nixpkgs `2786a2a` 2026-11-21 → `a349d4b` 2026-12-09)

| Component | Before | After |
| --- | --- | --- |
| NixOS | 26.11.20261121.2786a2a | 27.05.20261209.a349d4b |
| Kernel | 7.3.5 | 7.3.8 |
| NVIDIA driver | 595.112.07 | 620.85.02 |
| systemd | 262 | 262.2 |
| podman | 6.1.4 | 6.2.1 |
| grafana | 13.3.1 | 13.3.2 |
| alloy | 1.21.3 | 1.22.0 |
| cloudflared | 2026.10.7 | 2026.11.1 |
| restic-rest-server | 0.14.0 | 0.15.0 |
| OpenSSH | 10.6p1 | 10.6p2 |
| nodejs | 24.22.2 | 24.22.3 |
| linux-firmware | 20261019 | 20261124 |

~188 packages updated plus 17 added in the system closure; prometheus, loki
and fail2ban were already current in that window. All flake inputs bumped
(disko, home-manager, nixos-hardware, nixvim, sops-nix, quadlet-nix
`07e4bc` → `b1ab23`, git-hooks, firefox-addons); the tag-pinned mistral-vibe
v3.1.3 and devenv v2.2.2 stayed put.

### Container images: floating tags → exact pins

Every image reference is now exactly pinned — the version tag whose amd64
manifest digest equals the floating tag's digest at resolution time, or
`tag@sha256` where the registry publishes no matching version tag (same style
as the existing caddy and openfoodfacts-mcp pins):

| Service | Was | Now pinned |
| --- | --- | --- |
| jellyfin | `jellyfin:latest` | `jellyfin:12.4` |
| open-webui | `open-webui:main` | `main@sha256:e395a164…` |
| searxng | `searxng:latest` | `2026.12.12-24d2ed53d` |
| signal-cli | `signal-cli-rest-api:rootless-latest` | `0.100-rootless` |
| speaches | `speaches:latest-cuda` | `0.8.1-cuda` |
| docling | `docling-serve-cpu:latest` | `v1.42.0` |
| minecraft | `minecraft-server:java25` | `java25@sha256:f9553f…` |
| llama.cpp | `llama.cpp:server-cuda` | `server-cuda-b13235` (running was b10156) |
| paperless | `paperless-ngx:latest` | `3.6.0` |
| paperless-db | `postgres:18` | `18.7` |
| home-assistant | `home-assistant:stable` | `2026.12.2` |
| zot | `zot:latest` | `v2.1.24` |
| blocky | `blocky:latest` | `v0.38.0` |
| bookorbit | `bookorbit:latest` | `3.12.0` |
| bookorbit-db | `pgvector:pg18` | `1.0.0-pg18` |
| paperless-broker | `valkey:9-alpine` | `9.2.2-alpine` |

Already pinned, unchanged: immich v3.1.0 (+cuda), immich-db vectorchord,
authelia 4.39.22, wger 2.7.0, immich-redis valkey 9.1.1, caddy and
openfoodfacts-mcp digests. Newer upstream deliberately not auto-bumped:
immich v3.4.2, authelia v4.39.28, speaches 0.8.3 (the floating tag still
resolves to 0.8.1).

### Removed

- **hermes** — container stack, caddy site, authelia domain, blocky split-DNS,
  the `hermes-tui` zsh alias and its quickshell comment, docs/hermes-tools.md.
  signal-cli survives but is now orphaned (hermes was its only consumer) —
  candidate for a future removal decision.
- **wger** — container stack (app/db/cache/worker/beat), both caddy sites
  including the public `:8443` tunnel route, docs/wger.md.

### Deploy incidents

1. First switch (gen 283) ended status 4: the nvidia CDI generator and llama
   failed with driver/library mismatch — old kernel 7.3.5 still running against
   the new 620.85.02 userspace. Resolved by the reboot (kernel 7.3.8, CDI
   regenerated, llama restarted manually).
2. **zot crash-looped** after the update. podman 6.2 changed rootful
   `keep-id:uid=50` to map to the host zot user (uid 50) instead of host root,
   and zot's registry tree plus its sops htpasswd were root-owned artifacts of
   the old mapping. Fixed live with `chown -R 50:50 /persist/zot/registry` and
   in the repo with `sops.secrets."zot-htpasswd".owner = "zot"` (gen 284).
3. Eight quadlet-nix units (jellyfin, docling, minecraft, searxng, signal-cli,
   openfoodfacts-mcp, open-webui, speaches) show `UnitFileState=bad ignored`
   after the quadlet-nix bump — cosmetic only: boot-start, manual start and
   switch restarts all verified working. Tracked in TODO.md.

### Verified live

Zero failed units. Prometheus/Grafana/Loki/Alloy ready. Blocky DNS and caddy
routing working. Immich, paperless (+db/broker), jellyfin, minecraft,
home-assistant, blocky, bookorbit (+db), docling, searxng, signal-cli and
zot running on their pinned images. open-webui and speaches down by design
(GPU-exclusivity autostart-off) and manually startable. hermes/wger units and
users gone.

### Follow-ups

- xps not rebuilt against the new lock (the zsh alias removal lands there too).
- Live cleanup on the server: `podman rm` the hermes/wger containers and the
  `wger(-proxy)` networks, `podman image rm` hermes-agent / wger/server:2.7.0 /
  postgres:15-alpine, delete `/persist/hermes` + `/persist/wger` if unwanted,
  drop `hermes-dashboard-env` from sops, remove the wger route in the
  Cloudflare tunnel dashboard (auth + photo stay).
- llama.cpp jumped b10156 → b13235: the `--models-memory-margin` re-add noted
  in the module is now testable.
