# Cloudflare Tunnel Entry Point

The server runs a remotely managed Cloudflare Tunnel using a SOPS-protected token.
Its dashboard routes are not declared in this repository. Caddy has a separate
HTTPS listener on host loopback port 8443, published only as `127.0.0.1:8443`.
Only `auth.cookiegigi.com` and `photo.cookiegigi.com` have routes on that listener.
The normal 80/443 listeners and their private-network policy remain for LAN use.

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
