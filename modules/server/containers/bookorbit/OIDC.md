# BookOrbit OIDC Rollout

Issuer: `https://auth.cookiegigi.com`. Client ID: `bookorbit`.

The Authelia client already exists in `configuration.yml` (added in 90fa056
"all service behind authelia") and matches what upstream expects:

- Public client, no secret; `token_endpoint_auth_method: none` (upstream:
  "Some providers (like Authelia) use public clients and do not need a
  secret").
- `response_types: [code]`, `grant_types: [authorization_code]`.
- Require PKCE with `S256`.
- `scopes: [openid, profile, email, groups]`.
- `authorization_policy: two_factor`.
- Exact redirect URIs: `https://bookorbit.cookiegigi.com/oauth2-callback` (web)
  and `bookorbit://oauth2-callback` (native apps — added 2027-01-02 after the
  Android app's authorize request was rejected with invalid_request; upstream
  OIDC docs / issue #1517). Server-side acceptance of the custom-scheme
  callback on 3.14.0 verified the same day (Android app login works end to
  end); upstream PR #554 (extra redirect URIs) was closed unmerged but is not
  needed in practice. Raw-quadlet reminder: authelia needs a manual restart
  after this config change (`systemctl daemon-reload && systemctl restart
  authelia.service` on the server).

No Authelia change is needed for the web flow.

## Account Safety

- The instance has an existing local account (created via the setup token).
  In **Settings > OIDC / SSO**, enable **Allow local account linking** so the
  OIDC username claim matches the existing local username, and keep
  **Auto-provision users** off. Without linking, the first SSO login either
  fails with "Your account has not been set up" (auto-provision off) or
  creates a duplicate account (auto-provision on) — upstream's documented
  most common login failure.
- Claim mapping defaults (`preferred_username` / `name` / `email` /
  `groups`) match Authelia. Use **Preview Claims** on the saved provider to
  confirm what Authelia actually returns before relying on a claim.
- No group mappings initially: permissions stay manual. Mappings sync on
  every login and remove permissions when the group disappears from the
  token, so add them only deliberately (one group maps to one permission).
- `DISABLE_LOCAL_AUTH=true` is set in container.nix (2027-01-02, before
  tunnel exposure): password sign-in is disabled and access is MFA-only
  through Authelia. The upstream precondition is met — the superuser account
  is linked to the enabled provider. Recovery if Authelia is unavailable:
  set it back to `false`, switch/restart, log in locally, re-check.

## Not declarative (upstream decision)

The provider connection (issuer, client ID, scopes, claim mapping, linking
and provisioning flags) is stored in the database (`app_settings` table, key
`oidc_config`) and configured only via the admin UI. Upstream's
`server/.env.example` states this explicitly and offers no file/env
equivalent (unlike immich's `IMMICH_CONFIG_FILE`). Env vars only tune
runtime behavior: `OIDC_ALLOW_LOCAL_ISSUERS` (set in container.nix),
`NODE_EXTRA_CA_CERTS`, `DISABLE_LOCAL_AUTH`, and cache/TTL knobs
(`OIDC_STATE_TTL_SECS`, `OIDC_DISCOVERY_CACHE_TTL_SECS`,
`OIDC_JWKS_CACHE_TTL_SECS`, `OIDC_CLOCK_TOLERANCE_SECS`,
`OIDC_TOKEN_EXCHANGE_TIMEOUT_MS` — defaults fine). The config rides the
postgres volume, so it survives rebuilds and restores with the restic
backup; the field values below are the reproduction recipe after a fresh DB.

## Deployment Prerequisites

- `addHosts = ["auth.cookiegigi.com:192.168.1.49"]` on the app container:
  the issuer resolves through the Caddy front door like LAN clients do,
  retaining HTTPS hostname and certificate validation (immich, zot,
  paperless, open-webui precedent). Caddy `private_only` accepts the
  container's private-range source IP.
- `OIDC_ALLOW_LOCAL_ISSUERS=true` (app env): the issuer resolves to private
  192.168.1.49 and upstream refuses private/local issuers by default, for
  both the discovery Test and the token exchange. Safe here: trusted
  homelab, the front door is LAN/VPN-only, and only `manage_app_settings`
  users can add providers.
- No private CA needed: the other four OIDC-consuming containers validate
  the same front-door certificate with no `NODE_EXTRA_CA_CERTS` anywhere in
  the repo, so it chains to a public root.
- The quadlet config-hash drop-in restarts bookorbit on switch because the
  `.container` text changes; no manual restart needed.
- App-side steps (superuser, after switching): **Settings > OIDC / SSO** →
  **Add Provider** → slug `authelia`, display name `Authelia`, issuer
  `https://auth.cookiegigi.com`, client ID `bookorbit`, client secret empty,
  scopes `openid profile email groups` → **Test** (green "Connected") →
  enable **Allow local account linking**, auto-provision off → **Save** →
  log out and sign in via the Authelia button (Authelia `two_factor`
  policy applies).
- Verify: the SSO login lands on the existing account (same books, sessions,
  permissions), local password login still works, and the login page shows
  the Authelia button for everyone once the provider is enabled.

## Verified Sources

- [BookOrbit OIDC / SSO docs](https://bookorbit.app/oidc/) — setup checklist,
  public Authelia clients need no secret, private issuers need
  `OIDC_ALLOW_LOCAL_ISSUERS=true`, redirect URI `/oauth2-callback`, claim
  mapping defaults, the local-account-linking warning, group mapping sync
  semantics.
- [.env.example](https://github.com/bookorbit/bookorbit/blob/main/.env.example)
  — `OIDC_ALLOW_LOCAL_ISSUERS`, `NODE_EXTRA_CA_CERTS`, `DISABLE_LOCAL_AUTH`.
- Sibling rollout docs: `../immich/OIDC.md`, `../paperless/OIDC.md`,
  `../open-webui/OIDC.md` (same issuer, same AddHost pattern).
