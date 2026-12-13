# Zot Registry Security

Zot enforces authorization on every access path, including host loopback and
container bridges. Caddy's private-source check remains in front of HTTPS.

| Identity | Repository | Allowed actions |
| --- | --- | --- |
| Anonymous | All, including cached upstream images | Read only |
| `caddy-publisher` | Exactly `caddy-cloudflare` | Read, create, update |
| `caddy-publisher` | All other repositories | Read only |
| Authelia SSO user | All | Read only |

No identity has delete or administrator privileges. Anonymous reads deliberately
allow LAN clients and reachable containers to download images; this does not
provide image confidentiality. Cache synchronization writes are performed by Zot
internally, not by granting anonymous clients write permissions.

The `/v2` and `/v2/*` HTTPS paths use Zot's native Basic authentication instead of
Authelia browser redirects. Other paths, including the web UI, still require
Authelia. Browser SSO does not confer publisher rights. Do not expose this hostname
through Cloudflare Tunnel.

## Web UI Login (Authelia OIDC)

The zui login page added by the newer Zot releases can authenticate through an
OpenID Connect provider instead of htpasswd. Zot is registered as the
confidential `zot` client in Authelia (two-factor policy, no PKCE — Zot only
sends PKCE for public clients), with the callback
`https://zot.cookiegigi.com/zot/auth/callback/oidc`. Zot maps the Authelia
`preferred_username` claim to the registry identity and `groups` to
access-control groups; both scopes are requested together with `openid`,
`profile` and `email`.

Because no access-control policy grants that identity more than the default,
an SSO login yields read-only browsing plus Zot API keys with the same
read-only permissions. Publisher pushes still require the `caddy-publisher`
htpasswd over `/v2`. The login flow resolves the issuer through the Caddy
front door (`AddHost=auth.cookiegigi.com:192.168.1.49`), so TLS verification
stays enabled and no direct Authelia port is reachable.

The whole config.json is rendered as a SOPS template
(`authelia-zot-client-secret` placeholder) because the OIDC client secret must
not live in the world-readable Nix store. `http.externalUrl` is required so
the browser redirects return to the Caddy origin.

### Bootstrap And Rotation

From the repository root, with access to the SOPS age key:

```sh
nix run path:.#bootstrap-zot-oidc
```

No interactive input is required: the script generates the confidential-client
credentials with Authelia's own generator and adds the encrypted entries
`authelia-zot-client-secret` (rendered into Zot's config template) and
`authelia-zot-client-digest` (mounted for Authelia). Both keys must always move
together. It refuses to overwrite existing keys; rotate a compromised client
with `nix run path:.#bootstrap-zot-oidc -- --rotate`, then redeploy. Until the
entries exist, secret installation fails, so bootstrap before switching.

After an explicitly approved server rebuild, refresh the generated Quadlets
and both consumers:

```sh
sudo systemctl daemon-reload
sudo systemctl restart authelia.service zot.service
sudo systemctl --no-pager --full status zot.service authelia.service
```

Then verify from the laptop: open `https://zot.cookiegigi.com` (Authelia
forward-auth first), and sign in on the Zot login page with the Authelia
provider. Expect the two-factor prompt and a return to the UI logged in as
your Authelia username. Registry CLI behavior is unchanged
(`podman login` still uses `caddy-publisher`).

## Publisher Credentials (htpasswd)

From the repository root, with access to the SOPS age key:

```sh
nix run path:.#bootstrap-zot
```

This prompts twice for a new, unique `caddy-publisher` password. Store it in your
password manager. The script adds only its bcrypt htpasswd entry as the encrypted
`zot-htpasswd` key in `secrets/secrets.yaml`; it does not activate services. It
refuses to overwrite an existing key. Do not edit secrets concurrently.

The default key location is `/persist/var/lib/sops-nix/key.txt`; use
`SOPS_AGE_KEY_FILE` if your authorized key is elsewhere. Never paste the password
into shell arguments or chat. Do not deploy before adding the encrypted key:
secret installation will otherwise fail. Review and include the encrypted file
alongside these configuration changes when committing/deploying.

After an explicitly approved server rebuild, refresh the generated Quadlets:

```sh
sudo systemctl daemon-reload
sudo systemctl restart zot.service
sudo systemctl restart caddy.service
sudo systemctl --no-pager --full status zot.service caddy.service
```

Zot's rootful `keep-id:uid=50,gid=50` maps the host `zot` user (UID/GID 50) into
the container 1:1. The htpasswd runtime secret is therefore zot-owned with mode
`0400` and mounted read-only. (Before the 2026-12-13 nixpkgs/podman bump,
rootful keep-id instead mapped the process to host root, leaving the secret and
the whole registry tree root-owned; the registry data under
`/persist/zot/registry` was chowned back to `50:50` in the same update.) No
credential is embedded in the Nix store. Rotating the SOPS
entry requires an explicit Zot restart to refresh its bind mount; Quadlet units
do not use SOPS `restartUnits` here.

To replace a forgotten or compromised publisher password, run from the repository
root with the SOPS key available:

```sh
nix run path:.#bootstrap-zot -- --rotate
```

This requires an existing `zot-htpasswd` entry and prompts twice for its replacement
password, preserving other secrets. Save the new password in your password manager.
Deploy the updated encrypted secrets with an approved server rebuild, then restart
`zot.service`. The old password remains active until the deployed secret and running
container are refreshed. Log in again with Podman to replace cached credentials.

## Verify Authorization

On the server, test the direct loopback path, not just Caddy:

```sh
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5050/v2/
curl -sS -o /dev/null -w '%{http_code}\n' \
  http://127.0.0.1:5050/v2/caddy-cloudflare/manifests/2.11.4 \
  -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
curl -sS -o /dev/null -w '%{http_code}\n' -X POST \
  http://127.0.0.1:5050/v2/caddy-cloudflare/blobs/uploads/
```

Expect `200`, `200` (if that tag exists), and `401` or `403`, respectively. A `202`
on the anonymous upload test means writes are still allowed: stop and investigate.
Connection failures or missing images do not prove authorization works.

From the laptop, repeat the anonymous upload test through
`https://zot.cookiegigi.com/v2/caddy-cloudflare/blobs/uploads/`. It must return a
registry authorization error, not an Authelia redirect. Then check an authenticated
cache write is denied (curl prompts for the password):

```sh
curl --user caddy-publisher -sS -o /dev/null -w '%{http_code}\n' -X POST \
  https://zot.cookiegigi.com/v2/ghcr-images/security-probe/blobs/uploads/
```

Expect `403`. Also verify the UI still requires Authelia and cached image pulls
work. Test an uncached upstream tag through the explicit loopback cache path;
successful ordinary upstream pulls can hide mirror failures through fallback.
Keep both cache-hit and cache-miss checks in the deployment checklist.

## Publish Caddy And Pin Its Digest

Build and publish from the laptop over verified HTTPS, after deploying both Zot
and Caddy configuration changes:

```sh
podman login --username caddy-publisher zot.cookiegigi.com
make -C images caddy
podman logout zot.cookiegigi.com
```

The login prompts for the password. Use the same rootless user for login and
publishing; Podman's default runtime credential storage is intentionally temporary.
Do not use `--tls-verify=false` or persist a new auth file unnecessarily. The
server's `zot.cookiegigi.com` host override resolves to loopback for port 5050,
whereas normal Caddy HTTPS binds the LAN address, so these HTTPS commands are
intended for the laptop, not the server.

The push writes the registry manifest digest to `images/caddy-cloudflare.digest`
(ignored by Git). After checking the build and the successful authenticated push,
use that exact `sha256:...` value in
`modules/server/containers/caddy/containers.nix`:

```ini
Image=zot.cookiegigi.com:5050/caddy-cloudflare@sha256:<verified-manifest-digest>
```

This is a template, not a valid digest to deploy. The loopback pull reference is
intentional: Caddy must not depend on its own HTTPS listener to pull its image.
The HTTPS publisher and loopback reader access the same Zot repository. Test the
digest pull from the server before switching Caddy to it.

The configuration pins Caddy to the manifest digest recorded by the successful
authenticated push. Repeat this build, push, and pin workflow for future updates.
The Makefile keeps temporary blobs in `images/.tmp` and image storage in
`images/.storage`, outside the ephemeral root tmpfs; both paths are Git-ignored.
Registry authorization prevents unauthenticated replacement, but does not make
mutable tags immutable. Do not trust a digest fetched solely from
the previously writable registry as evidence of a trusted build. Zot itself also
still uses its existing `latest` image reference; version/digest pinning and
regular reviewed updates remain follow-up work.

## Validation Scope

The policy passed isolated tests against upstream Zot v2.1.21: anonymous reads,
publisher creates/updates, rejection of anonymous writes, wrong credentials,
publisher writes outside the exact repository, and all tested delete attempts.
This does not certify the deployed `latest` image, cache synchronization, the
web UI, the OIDC login flow, or the live Podman secret mapping. Validate those
after deployment before considering the rollout complete.
