{
  config,
  pkgs,
  ...
}: let
  zotConf = pkgs.writeText "config.json" ''
    {
      "storage": {
        "rootDirectory": "/var/lib/registry"
      },
      "http": {
        "address": "0.0.0.0",
        "port": "5000",
        "compat": ["docker2s2"],
        "auth": {
          "htpasswd": { "path": "/run/secrets/zot-htpasswd" },
          "failDelay": 5
        },
        "accessControl": {
          "repositories": {
            "**": {
              "anonymousPolicy": ["read"],
              "defaultPolicy": ["read"]
            },
            "caddy-cloudflare": {
              "anonymousPolicy": ["read"],
              "defaultPolicy": ["read"],
              "policies": [{
                "users": ["caddy-publisher"],
                "actions": ["read", "create", "update"]
              }]
            }
          }
        }
      },
      "log": {
        "level": "info"
      },
      "extensions": {
        "sync": {
          "enable": true,
          "registries": [
            {
              "urls": ["https://ghcr.io"],
              "content": [
                {
                  "prefix": "**",
                  "destination": "/ghcr-images"
                }
              ],
              "onDemand": true,
              "tlsVerify": true
            },
            {
              "urls": ["https://docker.io/library"],
              "content": [
                {
                  "prefix": "**",
                  "destination": "/docker-images"
                }
              ],
              "onDemand": true,
              "tlsVerify": true
            }
          ]
        },
        "search": {
          "enable": true,
          "cve": {
            "updateInterval": "2h"
          }
        },
        "ui": {
          "enable": true
        },
        "mgmt": {
          "enable": true
        }
      }
    }
  '';
in {
  environment.etc = {
    "containers/systemd/zot.network".text = ''
      [Network]
      NetworkName=zot

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/zot.container".text = ''
      [Unit]
      Description=Zot OCI registry
      After=network-online.target

      [Container]
      Image=ghcr.io/project-zot/zot:v2.1.24
      ContainerName=zot
      Network=zot.network
      # Keep bootstrap and pull-through mirrors local; Caddy uses zot.network.
      PublishPort=127.0.0.1:5050:5000
      Volume=${zotConf}:/etc/zot/config.json:ro
      Volume=${config.sops.secrets."zot-htpasswd".path}:/run/secrets/zot-htpasswd:ro
      Volume=/persist/zot/registry:/var/lib/registry
      UserNS=keep-id:uid=50,gid=50
      Environment=TZ=Europe/Paris

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
