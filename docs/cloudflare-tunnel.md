# Cloudflare Tunnel Entry Point

The server runs a remotely managed Cloudflare Tunnel using a SOPS-protected token.
Its dashboard routes are not declared in this repository. Caddy has a separate
HTTPS listener on host loopback port 8443, published only as `127.0.0.1:8443`.
Only `auth.cookiegigi.com` and `photo.cookiegigi.com` have routes on that listener.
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

Keep TLS certificate verification enabled (do not enable `noTLSVerify`). Caddy
obtains certificates with Cloudflare DNS-01; wait for both certificates to be
available before cutting over. Set the TLS origin server name for each route so
certificate verification works even though the service URL uses a loopback IP.

Remove any previous tunnel hostname or wildcard routes to the regular Caddy
listener (`:80` or `:443`), including routes using the internal domain names as
origins. Do not use an HTTP catch-all or a wildcard public hostname. A dashboard
operator with permission to change the tunnel can point it back at normal Caddy
or another local service: the allowlist on 8443 does **not** prevent that.
Restrict dashboard access and rotate the tunnel token if it is compromised.

Do not put a generic Cloudflare Access login in front of either hostname without
testing OIDC callbacks, discovery, Immich API and mobile clients. Authelia already
requires two factors for the configured OIDC clients; Immich still permits local
password login as a recovery path. Use Cloudflare WAF/rate limits suited to the
application traffic and review Cloudflare account MFA and audit logs. Avoid
forwarding authentication/identity headers from untrusted clients to backends.

## Verification

- From the server, request each origin with its corresponding SNI and Host, e.g.
  `curl --resolve auth.cookiegigi.com:8443:127.0.0.1 https://auth.cookiegigi.com:8443/`.
- Request an unlisted hostname on 8443 and confirm it receives no application
  response: `curl --resolve blocky.cookiegigi.com:8443:127.0.0.1 https://blocky.cookiegigi.com:8443/`.
  TLS may reject the hostname before Caddy returns an HTTP response.
- From outside the LAN, verify only the two intended public hostnames resolve to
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
  messaging. Separate bridges reduce lateral access but are not an outbound
  firewall: validate Podman's actual inter-bridge forwarding policy on the host.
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
  two-route allowlist above, and verified origin TLS. These dashboard settings
  cannot be verified or enforced by this flake.
- The local Zot registry currently permits unauthenticated writes. Loopback
  publication is not protection against local users or host-network containers.
  Configure authenticated push access and pin the custom Caddy image by a verified
  digest before treating its image supply chain as protected.
- Several images use mutable tags. Establish reviewed, digest-pinned updates;
  pinning without regular security updates is not sufficient.
- Other internal applications still share the general proxy network. Host-network
  Home Assistant can reach loopback services. Further isolation and backend
  authentication are needed for stronger protection against a compromised app.
