# Cloudflare Tunnel Entry Point

The server runs a locally managed Cloudflare Tunnel (migrated 2027-01-02 from
the dashboard-managed token tunnel; migration verified the same day — old
tunnel deleted, DNS records recreated with `cloudflared tunnel route dns`).
Ingress routes are declared in `modules/server/cloudflared.nix` and enforced by
this flake — the dashboard can no longer reroute them. Lesson from the
migration: the old tunnel's dashboard routes kept winning until it was
deleted (edge returned 525 while the new connector's metrics showed zero
requests), so delete old tunnels promptly when migrating. Caddy has a separate
HTTPS listener on host
loopback port 8443, published only as `127.0.0.1:8443`. Only
`auth.cookiegigi.com`, `photo.cookiegigi.com` and `bookorbit.cookiegigi.com`
have routes on that listener, mirrored as ingress rules in the tunnel config.
The normal 80/443 listeners are published only on `192.168.1.49` and retain
their private-network policy for LAN use. SSH is allowed through the host
firewall only from `192.168.1.0/24` and loopback, not public IPv6 addresses.

## DNS Cutover

Routing is declared in `modules/server/cloudflared.nix` (ingress rules with
`originServerName` per hostname, so origin TLS verification works even though
the service URL uses a loopback IP; `noTLSVerify` stays off, and a
`http_status:404` catch-all rejects anything unlisted). The dashboard only
holds the **DNS records** — three CNAMEs pointing at the tunnel:

| Hostname | CNAME target |
| --- | --- |
| `auth.cookiegigi.com` | `a267ae2d-cd47-45e7-8e3a-89e300558f19.cfargotunnel.com` |
| `photo.cookiegigi.com` | `a267ae2d-cd47-45e7-8e3a-89e300558f19.cfargotunnel.com` |
| `bookorbit.cookiegigi.com` | `a267ae2d-cd47-45e7-8e3a-89e300558f19.cfargotunnel.com` |

Caddy obtains certificates with Cloudflare DNS-01; wait for all certificates
to be available before cutting over.

Do not point any record at the regular Caddy listener (`:80` or `:443`), at
internal domain names, or at a wildcard/HTTP catch-all. Dashboard access still
matters: an operator can repoint the CNAMEs at a different tunnel. Restrict
dashboard access, enforce account MFA, and rotate the tunnel credentials if
compromised.

Do not put a generic Cloudflare Access login in front of these hostnames without
testing OIDC callbacks, discovery, application APIs and mobile clients. Authelia
already requires two factors for the configured OIDC clients; Immich still
permits local password login as a recovery path. BookOrbit signs in through
Authelia OIDC (two factors) with local password login disabled
(`DISABLE_LOCAL_AUTH=true` since 2027-01-02), so its public access is
MFA-only; recovery is setting it back to `false` and restarting. Use Cloudflare WAF/rate limits
suited to the application traffic and review Cloudflare account MFA and audit
logs. Avoid forwarding authentication/identity headers from untrusted clients
to backends.

## Verification

- On the server, `journalctl -u cloudflared` shows the registered ingress
  rules at startup (three hostnames plus the `http_status:404` catch-all);
  the module in `modules/server/cloudflared.nix` is the declared source of
  truth.
- From the server, request each origin with its corresponding SNI and Host, e.g.
  `curl --resolve auth.cookiegigi.com:8443:127.0.0.1 https://auth.cookiegigi.com:8443/`.
- Request an unlisted hostname on 8443 and confirm it receives no application
  response: `curl --resolve blocky.cookiegigi.com:8443:127.0.0.1 https://blocky.cookiegigi.com:8443/`.
  TLS may reject the hostname before Caddy returns an HTTP response.
- From outside the LAN, verify only the three intended public hostnames
  resolve to the tunnel and serve their respective applications; verify all
  other service hosts are inaccessible from the tunnel. Check web and mobile
  OIDC login (Immich and BookOrbit), local Immich login, and certificate
  verification. Keep router port forwarding and
  public IPv6 ingress disabled.

This listener is an origin allowlist, not an authorization layer. Local processes
can connect to loopback, and LAN clients can still access the normal listeners.

## Host Hardening and Deployment

- Immich no longer joins the shared `caddy` application network. Caddy reaches
  it through the separate `immich` network; its database and ML network remain
  separate from the proxy. The server and ML containers drop Linux capabilities
  and disallow privilege gains, retaining their existing GPU access.
- Signal's unauthenticated HTTP API is on a dedicated bridge with no published
  host port. Internet egress remains enabled for
  messaging. Both Immich bridges and the Signal bridge explicitly set
  `isolate=true` to block traffic between them. In Podman 5 this applies only
  when both bridges opt in; it does not block access to other, non-isolated
  bridges or act as an outbound destination allowlist.
- Rotating the SOPS tunnel credentials restarts `cloudflared.service` so its
  systemd credential is refreshed. Raw-quadlet containers (caddy, authelia,
  immich, zot) do NOT pick up `.container`/Caddyfile changes on switch — run
  `sudo systemctl daemon-reload && sudo systemctl restart <unit>` on the server
  after changing them (learned 2027-01-02: caddy kept serving the pre-bookorbit
  Caddyfile through two switches). quadlet-nix containers (bookorbit) auto-restart
  via their config-hash drop-in.
- Immich password login is intentionally retained. Public photo access is **not
  MFA-only**; use strong unique passwords and review sessions and API keys.

After an approved rebuild, reload systemd and restart `caddy.service`,
`immich-server.service`, `immich-machine-learning.service`, and
`signal-cli.service` in a maintenance window. Quadlet configuration changes must
recreate the running containers to take effect. Keep an existing LAN SSH session
open and confirm a second key-authenticated session works before disconnecting.
Check Immich uploads, mobile login, SSO, GPU jobs, and Signal send/receive.

Inspect `podman inspect` and `podman network inspect` as root to confirm the
network memberships and capability settings. From the Immich container, confirm
that Signal's HTTP API and unrelated AI backends cannot be reached, including by
their bridge IPs, not just DNS names. Check both IPv4 and IPv6 externally, including
direct access to the server's public addresses, not just Cloudflare hostnames.

### Remaining Risks

- Ingress routing is enforced by this flake (locally managed tunnel), but the
  DNS CNAMEs remain dashboard-side: a Cloudflare administrator can repoint
  them at a different tunnel or origin. Enforce account MFA, minimum dashboard
  permissions, and verified origin TLS. The tunnel credentials JSON is as
  sensitive as the old token — keep it sops-encrypted and rotate on compromise.
- Zot requires native publisher authentication once its credential is bootstrapped
  and the updated service is deployed; see [Zot Registry Security](zot-security.md).
  Caddy is pinned to the digest recorded by the authenticated custom-image push.
  Loopback publication alone is not protection against local users or
  host-network containers.
- All container images are exactly pinned (version tags, or `tag@sha256` digests
  where the registry publishes no version tag). Pins without regular security
  updates are not sufficient: review and bump them deliberately.
- Other internal applications still share the general proxy network. Host-network
  Home Assistant can reach loopback services. Further isolation and backend
  authentication are needed for stronger protection against a compromised app.

## Applying the Bridge Isolation Fix

A live test found that Immich could reach Signal by IP despite separate bridge
membership. Podman 5.8.6 / Netavark 1.17.2 require explicit isolation on both
bridges. The `immich`, `immich-internal`, and `signal-cli` networks now opt in.
The shared `caddy` bridge is intentionally unchanged: Immich's SSO currently
uses Caddy's published LAN port, which may DNAT to that bridge. A broader policy
must account for that HTTPS path before isolating the remaining networks.

Existing networks are NOT updated by Quadlet's `network create --ignore`.
After an approved rebuild, use a maintenance window to recreate only these
three networks. This interrupts photo services, Signal, and Caddy.
Record the current network configuration first. Do not use `--force`, network
pruning, or volume removal; if removal reports an attached container, investigate
that consumer rather than forcing deletion.

```bash
sudo podman network inspect immich immich-internal signal-cli
sudo systemctl stop caddy.service signal-cli.service immich-server.service immich-machine-learning.service immich-database.service immich-redis.service
sudo systemctl stop immich-network.service immich-internal-network.service signal-cli-network.service
sudo podman network rm immich immich-internal signal-cli
sudo systemctl daemon-reload
sudo systemctl start immich-network.service immich-internal-network.service signal-cli-network.service
sudo podman network inspect immich immich-internal signal-cli
sudo systemctl start immich-database.service immich-redis.service immich-machine-learning.service immich-server.service signal-cli.service caddy.service
```

If stopping the network units already removed their networks, skip removing those
names. Confirm each recreated network has `"isolate": "true"` in its options
before starting the containers. Container addresses may change after recreation.

Retest Immich-to-Signal using Signal's new bridge IP, not its old IP or DNS name:

```bash
signal_ip=$(sudo podman inspect signal-cli --format '{{(index .NetworkSettings.Networks "signal-cli").IPAddress}}')
sudo podman exec immich-server node -e '
fetch("http://" + process.argv[1] + ":8080/api/v1/check", {signal: AbortSignal.timeout(5000)})
  .then(r => {console.error("FAIL: Signal reachable, HTTP", r.status); process.exitCode = 1;})
  .catch(e => console.log("Connection failed:", e.cause?.code || e.message));
' "$signal_ip"
```

Any HTTP response means isolation failed. A timeout is consistent with isolation
only after confirming Signal is healthy. A refused
connection or missing Node executable is inconclusive. Verify Signal send/receive,
Immich local login and SSO, uploads, ML processing, and external Caddy access.
Repeat the isolation test after a firewall reload and reboot to check persistence.
