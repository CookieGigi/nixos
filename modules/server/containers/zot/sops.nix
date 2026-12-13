{config, ...}: let
  # The client secret is rendered by SOPS at activation time; the OIDC
  # provider config cannot live in the world-readable Nix store.
  zotConfig = builtins.toJSON {
    storage = {
      rootDirectory = "/var/lib/registry";
    };

    http = {
      address = "0.0.0.0";
      port = "5000";
      # Redirect target for the OIDC browser flow; Caddy serves this origin.
      externalUrl = "https://zot.cookiegigi.com";
      compat = ["docker2s2"];

      auth = {
        htpasswd = {
          path = "/run/secrets/zot-htpasswd";
        };
        failDelay = 5;
        # Browser/UI login only: CLI clients keep using Basic htpasswd on /v2.
        openid = {
          providers = {
            oidc = {
              name = "Authelia";
              clientid = "zot";
              clientsecret = config.sops.placeholder."authelia-zot-client-secret";
              issuer = "https://auth.cookiegigi.com";
              scopes = ["openid" "profile" "email" "groups"];
              claimMapping = {
                username = "preferred_username";
                groups = "groups";
              };
            };
          };
        };
      };

      accessControl = {
        repositories = {
          "**" = {
            anonymousPolicy = ["read"];
            defaultPolicy = ["read"];
          };
          "caddy-cloudflare" = {
            anonymousPolicy = ["read"];
            defaultPolicy = ["read"];
            policies = [
              {
                users = ["caddy-publisher"];
                actions = ["read" "create" "update"];
              }
            ];
          };
        };
      };
    };

    log = {
      level = "info";
    };

    extensions = {
      sync = {
        enable = true;
        registries = [
          {
            urls = ["https://ghcr.io"];
            content = [
              {
                prefix = "**";
                destination = "/ghcr-images";
              }
            ];
            onDemand = true;
            tlsVerify = true;
          }
          {
            urls = ["https://docker.io/library"];
            content = [
              {
                prefix = "**";
                destination = "/docker-images";
              }
            ];
            onDemand = true;
            tlsVerify = true;
          }
        ];
      };
      search = {
        enable = true;
        cve = {
          updateInterval = "2h";
        };
      };
      ui = {
        enable = true;
      };
      mgmt = {
        enable = true;
      };
    };
  };
in {
  sops = {
    secrets = {
      # Podman's rootful keep-id now maps container UID 50 to the host zot user
      # (uid 50) instead of host root, so the process reads the secret as its own
      # uid — it must be zot-owned.
      # Restart zot.service explicitly after rotating this bind-mounted secret.
      "zot-htpasswd" = {
        mode = "0400";
        owner = "zot";
        group = "zot";
      };

      # Consumed only through the template below; not mounted as a standalone file.
      "authelia-zot-client-secret" = {};
    };

    templates."zot-config.json" = {
      owner = "zot";
      group = "zot";
      mode = "0400";
      # The bootstrap generates hexadecimal client secrets, so placeholder
      # substitution cannot break JSON escaping.
      content = zotConfig;
    };
  };
}
