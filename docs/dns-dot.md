# DNS over TLS + DNSSEC — xps ↔ blocky (2027-01-02)

Implements the "Reduce xps network exposure" TODO item (user call 2027-01-02:
LLMNR/mDNS off, Steam openings kept as-is, DNSSEC on, DoT included now;
closeout same day: service names via /etc/hosts + blocky `dnssec.validate:
true`, both user calls). Branch `vibe/xps-network-exposure`.

## Architecture

- **Home wifi only, per-link.** The `Cencurut` NM profile
  (`modules/desktop/networks/wifi-home.nix`) resolves exclusively through
  blocky: `ipv4.ignore-auto-dns=true` + `dns=192.168.1.49#blocky.cookiegigi.com;`
  + per-link DoT. `ipv6.ignore-auto-dns=true` drops the DHCPv6 resolvers too.
- **Per-link, never global.** resolved's global `DNSOverTLS` stays off:
  every link inherits the global setting, so strict globally would break
  away-from-home wifi whose DHCP resolver lacks DoT. Away profiles keep
  their DHCP DNS exactly as before (plaintext).
- **NM strips the `#hostname` — dispatcher re-pushes it.** NM 1.58 accepts
  the `ip#hostname` syntax in the keyfile but drops the name before pushing
  DNS servers to resolved (proven live 2027-01-02: resolved received bare
  `192.168.1.49` + strict → cert hostname mismatch → no DNS). The dispatcher
  script `modules/desktop/networks/cencurut-dot-strict.nix` (installed to
  `/etc/NetworkManager/dispatcher.d/90-cencurut-dot-strict`, root 0755) runs
  on every Cencurut up/renew event and re-pushes
  `resolvectl dns <if> '192.168.1.49#blocky.cookiegigi.com'` +
  `resolvectl dnsovertls <if> yes` — resolvectl accepts the `ip#SNI` syntax
  (resolvectl(1)).
- **Safe fallback.** The profile's own `connection.dns-over-tls = 1`
  (opportunistic): if the dispatcher ever fails or NM changes behavior, the
  link degrades to encrypted-unauthenticated DoT instead of no DNS (the
  strict+bare-IP failure mode is a full DNS outage — proven live).
- **DNSSEC=true globally** (`modules/desktop/core-desktop.nix`) — fail-closed
  validation, inherited by away links too (accepted risk; runtime escape
  hatch: `resolvectl dnssec <link> no`). Proven working end-to-end through
  blocky 2027-01-02: isc.org/debian.org authenticate, www.dnssec-failed.org
  is rejected ("DNSSEC validation failed") — the original
  sigok/sigfail.verteiltesysteme.net test domains are NXDOMAIN since
  2027-01 (retired). Note: unsigned zones (e.g. archlinux.org — no DS
  record) correctly show "authenticated: no" while still resolving.
- **Service names via /etc/hosts, not DNS** (`networking.hosts` in
  `core-desktop.nix`, user call 2027-01-02): `cookiegigi.com` is
  DNSSEC-signed (DS `2371 13 2`), so blocky's unsigned `customDNS` answers
  for the 14 `*.cookiegigi.com` service names can never pass resolved's
  fail-closed validation — they resolve locally to 192.168.1.49 instead
  (bypasses DNS entirely). Keep in sync with the `customDNS` mapping in
  `modules/server/containers/blocky/container.nix`.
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
  Publicly trusted → strict DoT validates against the system trust store;
  no local CA, no cert material in sops. Renewal:
  `acme-renew-blocky.cookiegigi.com.timer`; `reloadServices` restarts
  blocky on renewal. Live 2027-01-02: issued in 16 s at first server
  switch, chain ISRG Root X2 → Root YE → YE1 → blocky.cookiegigi.com,
  `openssl s_client -verify_hostname` returns 0 (ok).
- **postRun copy**: ACME state dirs are `0750 acme:*` — not traversable by
  the container process. The postRun (root, on every issuance/renewal)
  copies `fullchain.pem`+`key.pem` into `/persist/blocky/certs`
  (`blocky:blocky`, dir 0750, files 0640). `users.nix` is wired in:
  uid/gid 53 `blocky` = the container's `keep-id:uid=53,gid=53` (verified
  unique in config and free on the live server).
- **`/var/lib/acme` persisted** (server root is tmpfs) — account key, lego
  state, minica CA; without it every boot would re-issue.
- **Ordering**: blocky is `Wants`/`After`
  `acme-order-renew-blocky.cookiegigi.com.service` (the lego issuance
  service — NOTE: `acme-blocky.cookiegigi.com.service` is only the minica
  self-signed placeholder, do not order against it). If ACME fails (no
  internet), blocky still starts (Wants ≠ Requires) and crash-loops on the
  empty cert dir until a cert lands — self-healing via `Restart=always`;
  the server's resolv.conf (`127.0.0.1` + `1.1.1.1`) lets ACME itself
  resolve meanwhile.
- **DNSSEC validation enabled** (`dnssec.validate: true` in the blocky
  config, user call 2027-01-02): fixes the cache-poisoning root cause of
  the flaky-browsing incident — with validation off, blocky cached whatever
  the querying client's DO bit produced, so a non-DO client (phone) priming
  a name stripped RRSIGs for every validating client ("no-signature" bogus;
  reproduced live: `delv @192.168.1.49` → "insecurity proof failed"). With
  validation on, DO is set on all upstream queries, cached entries always
  carry full proofs, and stripping happens per-client at serve time
  (proven on an exact local 0.38.0 replica: same sequence → delv "fully
  validated", positive answers keep RRSIGs+AD on cache hits, unsigned zones
  unaffected). Side effects: bogus domains now SERVFAIL for ALL LAN clients
  (LAN-wide protection); local answers (customDNS, blocking) are served
  without validation; the first query per zone does DNSKEY/DS chain lookups
  (results cached 1 h). Accepted risk: a validator false-positive breaks a
  domain for every client — one-line revert, EDE codes + `log.level: debug`
  diagnose it.

## Deploy

1. Merge `vibe/xps-network-exposure` to main.
2. Server first: `make server-switch` (issues the cert; watch
   `journalctl -u acme-order-renew-blocky.cookiegigi.com -f` — success looks
   like "Installing new certificate" + the postRun copy; check
   `sudo ls -la /persist/blocky/certs` and `systemctl is-active blocky`).
   **Then restart blocky explicitly — the switch does NOT do it.**
   `nixos-rebuild switch` deploys the new unit file (daemon-reload
   regenerates it — `systemctl cat blocky` shows the new config path) but
   does not restart quadlet-generated services on content-only `.container`
   changes (proven live 2027-01-02: the switch deployed the new config
   while the blocky process kept running since the previous switch with
   the old config in memory, and the delv poisoning probe still failed
   pre-fix). Run `ssh -t server 'sudo systemctl restart blocky'` (or on the
   server: `sudo systemctl restart blocky`), then confirm the restart took:
   `systemctl show blocky -p ActiveEnterTimestamp` must be newer than the
   switch. Only then is `dnssec.validate: true` live — watch
   `sudo journalctl -u blocky -f` for validation errors (EDE codes); the
   first query per zone is slower (DNSKEY/DS chain lookups, cached 1 h).
   The same gap applies to every quadlet service (see the TODO side-find
   item on `make server-switch`).
3. xps: `sudo nixos-rebuild switch --flake .#xps`, then reactivate the home
   profile so NM pushes the per-link DNS settings and the dispatcher fires:
   `sudo nmcli con up Cencurut` (brief wifi reconnect). **Must be sudo**:
   the wifi psk is agent-owned (`psk-flags=1`) and served by
   `nm-file-secret-agent` running as root — NM only consults root-run agents
   for root/system-initiated activations (nixpkgs#577135), so a plain-user
   `nmcli con up` fails with "No agents were available" AND drops the
   currently-working connection in the process (learned live 2027-01-02).
   Boot autoconnect is a system request and always works; a reboot is an
   equally valid alternative. The switch also deploys the /etc/hosts
   service-name entries.

## Verify (post-switch)

```sh
resolvectl status            # link wlp0s20f3 must show:
                             #   DNS Servers: 192.168.1.49#blocky.cookiegigi.com
                             #   Protocols: +DNSOverTLS (strict, set by dispatcher)
                             # Global: -LLMNR -mDNS, DNSSEC=yes
resolvectl query isc.org                   # signed zone: "authenticated: yes"
resolvectl query archlinux.org             # unsigned zone: resolves, "authenticated: no" (correct)
resolvectl query www.dnssec-failed.org     # deliberately bogus zone: must FAIL validation
resolvectl query grafana.cookiegigi.com    # service name → 192.168.1.49 via /etc/hosts
                                           # (local — no DNS/DNSSEC involved)
# encrypted transport check: any network query on the Cencurut link must say
# "acquired via local or encrypted transport: yes"
# cache-poisoning regression probe (pick a name not yet in blocky's cache):
R="probe$RANDOM.debian.org"
dig +nodnssec @192.168.1.49 $R A >/dev/null  # prime WITHOUT DO (phone simulation)
delv @192.168.1.49 $R A                      # must say "fully validated"
                                             # (before the fix: "insecurity proof failed")
```

If the link shows a bare `192.168.1.49` without `#blocky.cookiegigi.com`,
the dispatcher did not fire — check
`journalctl -u NetworkManager | grep dispatcher` and run the script by hand:
`sudo /etc/NetworkManager/dispatcher.d/90-cencurut-dot-strict wlp0s20f3 up`
(with `CONNECTION_ID=Cencurut` in the environment).

## Server-off behavior (known caveat, verify once)

With the home link pointing only at blocky, a powered-off server leaves the
link's DNS server dead. The resolved.conf man page says FallbackDNS is used
only "if no other DNS server information is known" — so fallback may NOT
cover a configured-but-dead server. Test once (user terminal, polkit):

```sh
sudo resolvectl dns wlp0s20f3 192.0.2.1 && sudo resolvectl domain wlp0s20f3 '~.'
resolvectl query archlinux.org        # answered via FallbackDNS? note result
sudo resolvectl revert wlp0s20f3; sudo nmcli con up Cencurut   # restore
```

If DNS dies with the server off and that is unacceptable, options: extend
the dispatcher with a reachability check that falls back to the router DNS,
or accept + document. Today's router→blocky forwarding has the same server
dependency, so this may be no regression — confirm with the test above.

## Rollback

Revert the merge (or `nixos-rebuild switch --rollback` on both hosts). xps
returns to DHCP DNS via the router; the server keeps the ACME state
(harmless) — the DoT listener simply loses its xps client. Reverting also
disables blocky's DNSSEC validation again (the cache-poisoning exposure
returns with it).
