{pkgs, ...}: let
  blockyConf = pkgs.writeText "blocky-config.yml" ''
    upstreams:
      groups:
        default:
          # Quad9 withdrew from France: dns10.quad9.net and both bootstrap
          # IPs are unreachable from FR networks, so blocky SERVFAILed every
          # query and every container inherited the outage (2026-12-06).
          # Cloudflare DoH verified live from this network (HTTP 200);
          # 1.1.1.1 also remains as the host resolv.conf fallback.
          - https://cloudflare-dns.com/dns-query
      timeout: 2s

    bootstrapDns:
      - tcp+udp:1.1.1.1

    blocking:
      denylists:
        ads:
          - https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt
      clientGroupsBlock:
        default:
          - ads
      blockType: zeroIp
      blockTTL: 10s
      loading:
        refreshPeriod: 24h

    caching:
      minTime: 5m
      maxTime: 30m
      prefetching: true
      prefetchExpires: 2h
      prefetchThreshold: 5

    # DNSSEC validation (blocky v0.38 feature; user call 2027-01-02). Root
    # cause of the xps flaky-browsing incident: with validation off, blocky
    # caches whatever the QUERYING client's DO bit produced — a non-DO client
    # (phone) priming a name stores a stripped answer, and every validating
    # client (xps resolved, DNSSEC=true) then gets "no-signature" bogus
    # (reproduced live: delv @192.168.1.49 → "insecurity proof failed").
    # With validate:true, DO is set on ALL upstream queries, so cached
    # entries always carry full RRSIG/NSEC material and per-client stripping
    # happens at serve time — proven on an exact local 0.38.0 replica: same
    # poisoning sequence → delv "fully validated", positive answers keep
    # RRSIGs+AD on cache hits, unsigned zones unaffected, bogus domains
    # (www.dnssec-failed.org) SERVFAIL for ALL LAN clients. Local answers
    # (customDNS, zeroIp blocking) are served WITHOUT validation, so service
    # names keep working for non-validating clients; xps resolves them via
    # /etc/hosts (core-desktop.nix) because cookiegigi.com is signed and
    # unsigned local answers can never pass resolved's validation.
    # Accepted risk: a validator false-positive SERVFAILs a domain for every
    # LAN client — one-line revert; EDE codes + log.level debug diagnose it.
    dnssec:
      validate: true

    customDNS:
      mapping:
        auth.cookiegigi.com: 192.168.1.49
        llama-cpp.cookiegigi.com: 192.168.1.49
        search.cookiegigi.com: 192.168.1.49
        docling.cookiegigi.com: 192.168.1.49
        photo.cookiegigi.com: 192.168.1.49
        zot.cookiegigi.com: 192.168.1.49
        blocky.cookiegigi.com: 192.168.1.49
        grafana.cookiegigi.com: 192.168.1.49
        bookorbit.cookiegigi.com: 192.168.1.49
        homeassistant.cookiegigi.com: 192.168.1.49
        openwebui.cookiegigi.com: 192.168.1.49
        paperless.cookiegigi.com: 192.168.1.49
        jellyfin.cookiegigi.com: 192.168.1.49

    statistics:
      enable: true

    queryLog:
      type: console

    ports:
      dns: 53
      http: 4000
      # DoT listener — cert/key mounted from /persist/blocky/certs (copied
      # there by the ACME postRun, see acme.nix). Before the first issuance
      # the dir is empty and blocky crash-loops on Restart=always until the
      # Let's Encrypt cert lands (self-healing, server resolv.conf has the
      # 1.1.1.1 fallback so ACME itself can still resolve).
      tls: 853

    certFile: /certs/fullchain.pem
    keyFile: /certs/key.pem

    log:
      level: info
      format: text
      timestamp: true
  '';
in {
  environment.etc = {
    "containers/systemd/blocky-proxy.network".text = ''
      [Network]
      NetworkName=blocky-proxy
      Internal=true
    '';

    "containers/systemd/blocky.network".text = ''
      [Network]
      NetworkName=blocky

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/blocky.container".text = ''
      [Unit]
      Description=Blocky DNS
      After=network-online.target
      # Start after the real ACME issuance attempt (acme-order-renew-* is the
      # lego service; acme-<cert> is only the minica self-signed placeholder)
      # so /persist/blocky/certs is populated when possible. Wants, not
      # Requires: blocky must still start and serve plain DNS if ACME fails
      # (e.g. no internet) — it crash-loops on the empty cert dir until the
      # cert lands, self-healing via Restart=always.
      Wants=acme-order-renew-blocky.cookiegigi.com.service
      After=acme-order-renew-blocky.cookiegigi.com.service

      [Container]
      Image=ghcr.io/0xerr0r/blocky:v0.38.0
      Network=blocky.network
      Network=blocky-proxy.network
      ContainerName=blocky
      PublishPort=127.0.0.1:53:53/tcp
      PublishPort=127.0.0.1:53:53/udp
      PublishPort=192.168.1.49:53:53/tcp
      PublishPort=192.168.1.49:53:53/udp
      PublishPort=192.168.1.49:853:853/tcp
      Volume=${blockyConf}:/app/config.yml:ro
      Volume=/persist/blocky/certs:/certs:ro
      UserNS=keep-id:uid=53,gid=53
      Environment=TZ=Europe/Paris

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
