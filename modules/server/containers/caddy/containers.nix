{pkgs, ...}: let
  caddyfile = pkgs.writeText "Caddyfile" ''
    {
      acme_dns cloudflare {env.CLOUDFLARE_API_TOKEN}
    }

    (private_only) {
      @outside not remote_ip private_ranges
      respond @outside "LAN/VPN access only" 403
    }

    (authelia) {
      # Never accept identity assertions supplied by a client.
      request_header -Remote-User
      request_header -Remote-Groups
      request_header -Remote-Email
      request_header -Remote-Name
      forward_auth authelia:9091 {
        uri /api/authz/forward-auth
        copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
      }
    }

    auth.cookiegigi.com {
      route {
        import private_only
        reverse_proxy authelia:9091
      }
    }

    # Cloudflared uses this separate loopback-published listener. Unknown hosts
    # have no route here, even if a tunnel hostname is added in the dashboard.
    https://auth.cookiegigi.com:8443 {
      reverse_proxy authelia:9091
    }

    https://photo.cookiegigi.com:8443 {
      reverse_proxy immich-server:2283
    }

    https://wger.cookiegigi.com:8443 {
      handle_path /static/* {
        root * /wger/static
        file_server
      }
      handle_path /media/* {
        root * /wger/media
        file_server
      }
      handle {
        reverse_proxy wger:8000
      }
    }

    *.cookiegigi.com {
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }
    }

    llama-cpp.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy llama:8080
      }
    }

    openwebui.cookiegigi.com {
      route {
        import private_only
        # Pyodide runs in an opaque-origin sandbox, so its requests carry no auth cookie.
        handle /pyodide/* {
          reverse_proxy open-webui:8080
        }
        handle {
          import authelia
          reverse_proxy open-webui:8080
        }
      }
    }

    docling.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy docling:5001
      }
    }

    comfyui.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy 192.168.1.14:8188
      }
    }

    hermes.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy hermes:9119
      }
    }

    search.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy searxng:8080
      }
    }

    zot.cookiegigi.com {
      route {
        import private_only
        # Registry clients use Zot credentials, not browser SSO redirects.
        @registry path /v2 /v2/*
        handle @registry {
          reverse_proxy zot:5000
        }
        handle {
          import authelia
          reverse_proxy zot:5000
        }
      }
    }

    blocky.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy blocky:4000
      }
    }

    grafana.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy 10.89.100.1:3000
      }
    }

    fileflows.cookiegigi.com {
      route {
        import private_only
        import authelia
        reverse_proxy fileflows:5000
      }
    }

    photo.cookiegigi.com {
      route {
        import private_only
        reverse_proxy immich-server:2283
      }
    }

    bookorbit.cookiegigi.com {
      route {
        import private_only
        reverse_proxy bookorbit:3000
      }
    }

    homeassistant.cookiegigi.com {
      route {
        import private_only
        reverse_proxy 10.89.100.1:8123
      }
    }

    paperless.cookiegigi.com {
      route {
        import private_only
        reverse_proxy paperless:8000
      }
    }

    jellyfin.cookiegigi.com {
      route {
        import private_only
        reverse_proxy jellyfin:8096
      }
    }

    wger.cookiegigi.com {
      route {
        import private_only
        handle_path /static/* {
          root * /wger/static
          file_server
        }
        handle_path /media/* {
          root * /wger/media
          file_server
        }
        handle {
          reverse_proxy wger:8000
        }
      }
    }
  '';
in {
  environment.etc = {
    "containers/systemd/caddy.network".text = ''
      [Network]
      NetworkName=caddy
      Options=metric=10
    '';

    "containers/systemd/caddy.container".text = ''
      [Unit]
      Description=Caddy
      After=network-online.target

      [Container]
      Image=zot.cookiegigi.com:5050/caddy-cloudflare@sha256:a01978ace74b5ea75ab2ccb9c8909615d3d5004a18790dd2dcd7e349cf60e0c2
      ContainerName=caddy
      # Keep a single default-route network for symmetric published-port replies.
      Network=caddy.network
      Network=authelia.network
      Network=blocky-proxy.network
      Network=bookorbit.network
      Network=fileflows-proxy.network
      Network=home-assistant-proxy.network:ip=10.89.100.2
      Network=immich.network
      Network=jellyfin.network
      Network=zot.network
      Network=wger-proxy.network
      PublishPort=192.168.1.49:80:80
      PublishPort=192.168.1.49:443:443
      PublishPort=192.168.1.49:443:443/udp
      PublishPort=127.0.0.1:8443:8443
      Volume=${caddyfile}:/etc/caddy/Caddyfile:ro
      Volume=/persist/caddy/srv:/srv
      Volume=/persist/caddy/data:/data
      Volume=/persist/caddy/config:/config
      Volume=/persist/wger/static:/wger/static:ro
      Volume=/persist/wger/media:/wger/media:ro
      UserNS=keep-id:uid=80,gid=80
      Environment=TZ=Europe/Paris
      EnvironmentFile=/run/secrets/caddy-env

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
