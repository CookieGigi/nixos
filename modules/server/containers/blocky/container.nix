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
        fileflows.cookiegigi.com: 192.168.1.49
        homeassistant.cookiegigi.com: 192.168.1.49
        hermes.cookiegigi.com: 192.168.1.49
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

      [Container]
      Image=ghcr.io/0xerr0r/blocky:latest
      Network=blocky.network
      Network=blocky-proxy.network
      ContainerName=blocky
      PublishPort=127.0.0.1:53:53/tcp
      PublishPort=127.0.0.1:53:53/udp
      PublishPort=192.168.1.49:53:53/tcp
      PublishPort=192.168.1.49:53:53/udp
      Volume=${blockyConf}:/app/config.yml:ro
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
