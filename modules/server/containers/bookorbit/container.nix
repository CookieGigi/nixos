{pkgs, ...}: {
  environment.etc = {
    # Raw network, kept verbatim per the TODO's network policy (§6: the
    # remaining raw networks stay raw; quadlet-nix containers reference
    # raw .network files — jellyfin precedent). The [Install] section
    # keeps the generated network unit enabled at boot, as before the
    # migration.
    "containers/systemd/bookorbit.network".text = ''
      [Network]
      NetworkName=bookorbit

      [Install]
      WantedBy=multi-user.target
    '';
  };

  virtualisation.quadlet.containers.bookorbit-db = {
    unitConfig = {
      Description = "BookOrbit PostgreSQL";
      After = ["network-online.target"];
    };
    containerConfig = {
      image = "docker.io/pgvector/pgvector:1.0.0-pg18";
      name = "bookorbit-db";
      networks = ["bookorbit.network"];
      volumes = ["/persist/bookorbit/postgres:/var/lib/postgresql/data"];
      environmentFiles = ["/run/secrets/bookorbit-db-env"];
      environments = {
        POSTGRES_USER = "bookorbit";
        POSTGRES_DB = "bookorbit";
        PGDATA = "/var/lib/postgresql/data/pgdata";
      };
      healthCmd = "pg_isready -U bookorbit -d bookorbit || exit 1";
      healthInterval = "10s";
      healthTimeout = "5s";
      healthRetries = 10;
      healthStartPeriod = "20s";
    };
    serviceConfig = {
      RestartSec = 5;
    };
  };

  virtualisation.quadlet.containers.bookorbit = {
    unitConfig = {
      Description = "BookOrbit";
      After = ["network-online.target" "bookorbit-db.service"];
      # The app is useless without its DB, but the health-gated
      # ExecStartPre below is the real wait; Requires keeps the pair's
      # lifecycle tied (DB stop takes the app down with it).
      Requires = ["bookorbit-db.service"];
      RequiresMountsFor = "/srv/sync/83_BOOKS";
    };
    containerConfig = {
      image = "ghcr.io/bookorbit/bookorbit:3.14.0";
      name = "bookorbit";
      networks = ["bookorbit.network"];
      # OIDC issuer resolves like LAN clients do: through the Caddy front
      # door, not container DNS (immich/zot/paperless/open-webui precedent).
      addHosts = ["auth.cookiegigi.com:192.168.1.49"];
      volumes = [
        "/persist/bookorbit/app:/data"
        # ro mirrors the host bind (drive-ingest.nix): only the sync daemon
        # writes the mirror. Pair with the app's "Read-only library" setting
        # (library File updates) so metadata edits stay in the database.
        "/srv/sync/83_BOOKS:/books:ro"
      ];
      environmentFiles = ["/run/secrets/bookorbit-app-env"];
      environments = {
        NODE_ENV = "production";
        PORT = "3000";
        POSTGRES_HOST = "bookorbit-db";
        POSTGRES_PORT = "5432";
        POSTGRES_USER = "bookorbit";
        POSTGRES_DB = "bookorbit";
        APP_URL = "https://bookorbit.cookiegigi.com";
        CLIENT_URL = "https://bookorbit.cookiegigi.com";
        TZ = "Europe/Paris";
        PUID = "402";
        PGID = "200";
        NODE_MAX_OLD_SPACE_SIZE = "auto";
        LIBRARY_BROWSE_ROOT = "/books";
        # The OIDC issuer resolves to private 192.168.1.49; upstream refuses
        # private/local issuers unless allowed. Trusted homelab: Caddy
        # private_only gates the front door to LAN/VPN.
        OIDC_ALLOW_LOCAL_ISSUERS = "true";
        # Password sign-in disabled 2027-01-02 before tunnel exposure: the
        # superuser account is linked to Authelia OIDC (two_factor), so
        # public access is MFA-only. Recovery: set false, restart (OIDC.md).
        DISABLE_LOCAL_AUTH = "true";
      };
      runInit = true;
      readOnly = true;
      tmpfses = ["/tmp:rw,mode=1777"];
      dropCapabilities = ["all"];
      addCapabilities = ["chown" "dac_override" "fowner" "setgid" "setuid"];
      noNewPrivileges = true;
      stopTimeout = 30;
    };
    serviceConfig = {
      # DB health wait, preserved from the raw quadlet: the app must not
      # start until postgres answers pg_isready.
      ExecStartPre = ["${pkgs.podman}/bin/podman wait --condition=healthy bookorbit-db"];
      RestartSec = 5;
    };
  };
}
