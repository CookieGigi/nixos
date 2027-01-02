# DNS over TLS + DNSSEC — xps ↔ blocky (2027-01-02)

Implements the "Reduce xps network exposure" TODO item (user call 2027-01-02:
LLMNR/mDNS off, Steam openings kept as-is, DNSSEC on, DoT included now).
Branch `vibe/xps-network-exposure`.

## Architecture

- **Home wifi only, per-link.** The `Cencurut` NM profile
  (`modules/desktop/networks/wifi-home.nix`) resolves exclusively through
  blocky: `ipv4.ignore-auto-dns=true` + `dns=192.168.1.49#blocky.cookiegigi.com;`
  + `connection.dns-over-tls=2` (strict). The `#hostname` suffix is the DoT
  server name resolved validates the certificate against (nm-settings
  ipv4.dns syntax, verified accepted by NM 1.58.1). `ipv6.ignore-auto-dns=true`
  drops the DHCPv6 resolvers too.
- **Per-link, never global.** resolved's global `DNSOverTLS` stays off:
  every link inherits the global setting, so strict globally would break
  away-from-home wifi whose DHCP resolver lacks DoT. Away profiles keep
  their DHCP DNS exactly as before (plaintext).
- **DNSSEC=true globally** (`modules/desktop/core-desktop.nix`) — fail-closed
  validation, inherited by away links too (accepted risk; runtime escape
  hatch: `resolvectl dnssec <link> no`). Viability proven pre-change:
  RRSIGs survive every resolver in the set (router, ISP IPv6, link-local,
  blocky direct — `dig +dnssec sigok.verteiltesysteme.net`).
- **LLMNR + mDNS disabled globally** — LAN-multicast name protocols, no
  consumer repo-wide (no avahi, no `.local` refs; server-side HA mDNS
  discovery is unaffected).
- **FallbackDNS = 1.1.1.1, 1.0.0.1** — 9.9.9.9 is unreachable from FR
  networks (quad9 withdrew; see the blocky TODO item). The global `DNS=`
  list was removed (the resolver moved per-link; keeps no plaintext path
  to blocky in the global scope).
- `dns` is written as a semicolon-joined **string**, not a list: the
  ensureProfiles INI generator (`pkgs.formats.ini` default) cannot render
  list values.

## Server side (`modules/server/containers/blocky/`)

- blocky DoT listener: `ports.tls: 853`, `certFile: /certs/fullchain.pem`,
  `keyFile: /certs/key.pem`; quadlet mounts `/persist/blocky/certs:/certs:ro`
  and publishes `192.168.1.49:853:853/tcp`. Firewall: 853/tcp scoped to
  `192.168.1.0/24` (iptables `nixos-fw`, same pattern as restic-server's
  8200 scoping; port 53's global opening is pre-existing).
- **Cert**: Let's Encrypt for `blocky.cookiegigi.com` via `security.acme`
  (`acme.nix`) + Cloudflare DNS-01, reusing the zone token Caddy uses
  (sops secret `cloudflare-dnszone-token` → template `blocky-acme-env` →
  `/run/secrets/blocky-acme-env`, `CLOUDFLARE_DNS_API_TOKEN`, 0400 root).
  Publicly trusted → xps strict DoT validates against the system trust
  store; no local CA, no cert material in sops. Renewal:
  `acme-renew-blocky.cookiegigi.com.timer`; `reloadServices` restarts
  blocky on renewal.
- **postRun copy**: ACME state dirs are `0750 acme:*` — not traversable by
  the container process. The postRun (root, on every issuance/renewal)
  copies `fullchain.pem`+`key.pem` into `/persist/blocky/certs`
  (`blocky:blocky`, dir 0750, files 0640). `users.nix` is wired in:
  uid/gid 53 `blocky` = the container's `keep-id:uid=53,gid=53` (verified
  unique in config and free on the live server).
- **`/var/lib/acme` persisted** (server root is tmpfs) — account key, lego
  state, minica CA; without it every boot would re-issue.
- **First boot**: blocky is ordered `Wants`/`After`
  `acme-order-renew-blocky.cookiegigi.com.service` (the lego issuance
  service — NOTE: `acme-blocky.cookiegigi.com.service` is only the minica
  self-signed placeholder, do not order against it). If ACME fails (no
  internet), blocky still starts (Wants ≠ Requires) and crash-loops on the
  empty cert dir until a cert lands — self-healing via `Restart=always`;
  the server's resolv.conf (`127.0.0.1` + `1.1.1.1`) lets ACME itself
  resolve meanwhile.

## Deploy

1. Merge `vibe/xps-network-exposure` to main.
2. Server first: `make server-switch` (issues the cert; watch
   `journalctl -u acme-order-renew-blocky.cookiegigi.com -f` — success looks
   like "Installing new certificate" + the postRun copy; check
   `ls -la /persist/blocky/certs` and `systemctl is-active blocky`).
3. xps: `sudo nixos-rebuild switch --flake .#xps`, then reactivate the home
   profile so NM pushes the new per-link DNS/DoT settings:
   `nmcli con up Cencurut` (brief wifi reconnect).

## Verify (post-switch)

```sh
resolvectl status            # Global: -LLMNR -mDNS, DNSSEC=yes;
                             # link wlp0s20f3: +DNSOverTLS, DNS server 192.168.1.49#blocky.cookiegigi.com
resolvectl query sigok.verteiltesysteme.net    # must resolve, "Data is authenticated: yes"
resolvectl query sigfail.verteiltesysteme.net  # must FAIL (bogus signature rejected)
resolvectl query grafana.cookiegigi.com         # customDNS still works via DoT
dig +tls @192.168.1.49 archlinux.org            # DoT listener answers (from xps)
```

## Server-off behavior (known caveat, verify once)

With the home link pointing only at blocky, a powered-off server leaves the
link's DNS server dead. The resolved.conf man page says FallbackDNS is used
only "if no other DNS server information is known" — so fallback may NOT
cover a configured-but-dead server. Test once (user terminal, polkit):

```sh
resolvectl dns wlp0s20f3 192.0.2.1 && resolvectl domain wlp0s20f3 '~.'
resolvectl query archlinux.org        # answered via FallbackDNS? note result
resolvectl revert wlp0s20f3; nmcli con up Cencurut   # restore
```

If DNS dies with the server off and that is unacceptable, options: NM
dispatcher failover script (switch profile DNS to the router when blocky:853
is unreachable), or accept + document. Today's router→blocky forwarding has
the same server dependency, so this may be no regression — confirm with the
test above.

## Rollback

Revert the merge (or `nixos-rebuild switch --rollback` on both hosts). xps
returns to DHCP DNS via the router; the server keeps the ACME state
(harmless) — optionally `podman exec blocky ...` no cleanup needed, the DoT
listener simply loses its xps client.
