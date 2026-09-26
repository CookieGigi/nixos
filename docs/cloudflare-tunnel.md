# Cloudflare Tunnel Entry Point

The server runs a remotely managed Cloudflare Tunnel using a SOPS-protected token.
Its dashboard routes are not declared in this repository. Caddy has a separate
HTTPS listener on host loopback port 8443, published only as `127.0.0.1:8443`.
Only `auth.cookiegigi.com`, `photo.cookiegigi.com`, and `wger.cookiegigi.com`
have routes on that listener.
The normal 80/443 listeners are published only on `192.168.1.49` and retain
their private-network policy for LAN use. SSH is allowed through the host
firewall only from `192.168.1.0/24` and loopback, not public IPv6 addresses.

## Dashboard Cutover

After deploying the server configuration, set **only** these public hostnames in
the Cloudflare Tunnel dashboard:

| Public hostname | Service URL | TLS origin server name |
| --- | --- | --- |
| `auth.cookiegigi.com` | `https://127.0.0.1:8443` | `auth.cookiegigi.com` |
| `photo.cookiegigi.com` | `https://127.0.0.1:8443` | `photo.cookiegigi.com` |
| `wger.cookiegigi.com` | `https://127.0.0.1:8443` | `wger.cookiegigi.com` |

Keep TLS certificate verification enabled (do not enable `noTLSVerify`). Caddy
obtains certificates with Cloudflare DNS-01; wait for all three certificates
to be available before cutting over. Set the TLS origin server name for each
route so certificate verification works even though the service URL uses a
loopback IP.
Set the wger hostname only after changing its initial `adminadmin` password.
Registration stays disabled; wger uses its own login without a second auth gate.

Remove any previous tunnel hostname or wildcard routes to the regular Caddy
listener (`:80` or `:443`), including routes using the internal domain names as
origins. Do not use an HTTP catch-all or a wildcard public hostname. A dashboard
operator with permission to change the tunnel can point it back at normal Caddy
or another local service: the allowlist on 8443 does **not** prevent that.
Restrict dashboard access and rotate the tunnel token if it is compromised.

Do not put a generic Cloudflare Access login in front of these hostnames without
testing OIDC callbacks, discovery, application APIs and mobile clients. Authelia
already requires two factors for the configured OIDC clients; Immich still
permits local password login as a recovery path. wger's native password is its
only login gate: use a unique strong password. Use Cloudflare WAF/rate limits
suited to the application traffic and review Cloudflare account MFA and audit
logs. Avoid forwarding authentication/identity headers from untrusted clients
to backends.

## Verification

- From the server, request each origin with its corresponding SNI and Host, e.g.
  `curl --resolve auth.cookiegigi.com:8443:127.0.0.1 https://auth.cookiegigi.com:8443/`.
- Check wger's origin with
  `curl --resolve wger.cookiegigi.com:8443:127.0.0.1 https://wger.cookiegigi.com:8443/`
  and its `/static/` assets; confirm the wger login works from outside the LAN.
- Request an unlisted hostname on 8443 and confirm it receives no application
  response: `curl --resolve blocky.cookiegigi.com:8443:127.0.0.1 https://blocky.cookiegigi.com:8443/`.
  TLS may reject the hostname before Caddy returns an HTTP response.
- From outside the LAN, verify only the three intended public hostnames resolve to
  the tunnel and serve their respective applications; verify all other service
  hosts are inaccessible from the tunnel. Check web and mobile OIDC login, local
  Immich login, and certificate verification. Keep router port forwarding and
  public IPv6 ingress disabled.

This listener is an origin allowlist, not an authorization layer. Local processes
can connect to loopback, and LAN clients can still access the normal listeners.

## Host Hardening and Deployment

- Immich no longer joins the shared `caddy` application network. Caddy reaches
  it through the separate `immich` network; its database and ML network remain
  separate from the proxy. The server and ML containers drop Linux capabilities
  and disallow privilege gains, retaining their existing GPU access.
- Signal's unauthenticated HTTP API is on a dedicated bridge shared only with
  Hermes, with no published host port. Internet egress remains enabled for
  messaging. Both Immich bridges and the Signal bridge explicitly set
  `isolate=true` to block traffic between them. In Podman 5 this applies only
  when both bridges opt in; it does not block access to other, non-isolated
  bridges or act as an outbound destination allowlist.
- Hermes configuration seeding runs as UID/GID 409 with no supplementary groups
  and no new privileges, rather than processing container-writable files as root.
- Rotating the SOPS tunnel token restarts `cloudflared.service` so its systemd
  credential is refreshed. Quadlet services still need explicit restarts.
- Immich password login is intentionally retained. Public photo access is **not
  MFA-only**; use strong unique passwords and review sessions and API keys.

After an approved rebuild, reload systemd and restart `caddy.service`,
`immich-server.service`, `immich-machine-learning.service`, `signal-cli.service`,
and `hermes.service` in a maintenance window. Quadlet configuration changes must
recreate the running containers to take effect. Keep an existing LAN SSH session
open and confirm a second key-authenticated session works before disconnecting.
Check Immich uploads, mobile login, SSO, GPU jobs, and Signal send/receive.

Inspect `podman inspect` and `podman network inspect` as root to confirm the
network memberships and capability settings. From the Immich container, confirm
that Signal's HTTP API and unrelated AI backends cannot be reached, including by
their bridge IPs, not just DNS names. Check both IPv4 and IPv6 externally, including
direct access to the server's public addresses, not just Cloudflare hostnames.

### Remaining Risks

- The remotely managed tunnel can still be rerouted by a Cloudflare administrator
  to other local origins. Enforce account MFA, minimum dashboard permissions, the
  three-route allowlist above, and verified origin TLS. These dashboard settings
  cannot be verified or enforced by this flake.
- Zot requires native publisher authentication once its credential is bootstrapped
  and the updated service is deployed; see [Zot Registry Security](zot-security.md).
  Caddy is pinned to the digest recorded by the authenticated custom-image push.
  Loopback publication alone is not protection against local users or
  host-network containers.
- Several images use mutable tags. Establish reviewed, digest-pinned updates;
  pinning without regular security updates is not sufficient.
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
three networks. This interrupts photo services, Signal, Hermes, and Caddy.
Record the current network configuration first. Do not use `--force`, network
pruning, or volume removal; if removal reports an attached container, investigate
that consumer rather than forcing deletion.

```bash
sudo podman network inspect immich immich-internal signal-cli
sudo systemctl stop caddy.service hermes.service signal-cli.service immich-server.service immich-machine-learning.service immich-database.service immich-redis.service
sudo systemctl stop immich-network.service immich-internal-network.service signal-cli-network.service
sudo podman network rm immich immich-internal signal-cli
sudo systemctl daemon-reload
sudo systemctl start immich-network.service immich-internal-network.service signal-cli-network.service
sudo podman network inspect immich immich-internal signal-cli
sudo systemctl start immich-database.service immich-redis.service immich-machine-learning.service immich-server.service signal-cli.service hermes.service caddy.service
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
only after confirming Signal is healthy and Hermes can still reach it. A refused
connection or missing Node executable is inconclusive. Verify Signal send/receive,
Immich local login and SSO, uploads, ML processing, and external Caddy access.
Repeat the isolation test after a firewall reload and reboot to check persistence.
