{pkgs, ...}: {
  environment.etc = {
    # Raw network, kept verbatim per the TODO's network policy (§6: the
    # remaining raw networks stay raw; quadlet-nix containers reference
    # raw .network files — jellyfin/bookorbit precedent). No [Install]
    # section, byte-identical to before the migration: the network starts
    # on demand via the containers' generated Requires=paperless-network.service.
    "containers/systemd/paperless.network".text = ''
      [Network]
      NetworkName=paperless
    '';
  };

  virtualisation.quadlet.containers = {
    paperless-db = {
      unitConfig = {
        Description = "Paperless PostgreSQL";
        After = ["network-online.target"];
        RequiresMountsFor = "/persist/paperless/postgres";
      };
      containerConfig = {
        image = "docker.io/library/postgres:18.7";
        name = "paperless-db";
        networks = ["paperless.network"];
        user = "405";
        group = "405";
        volumes = ["/persist/paperless/postgres:/var/lib/postgresql"];
        mounts = ["type=tmpfs,destination=/var/run/postgresql,tmpfs-mode=0770,U=true"];
        environmentFiles = ["/run/secrets/paperless-db-env"];
        environments = {
          POSTGRES_USER = "paperless";
          POSTGRES_DB = "paperless";
          PGDATA = "/var/lib/postgresql/18/docker";
        };
        healthCmd = "pg_isready -U paperless -d paperless";
        healthInterval = "10s";
        healthTimeout = "5s";
        healthRetries = 10;
        healthStartPeriod = "20s";
        dropCapabilities = ["all"];
        noNewPrivileges = true;
      };
      serviceConfig = {
        RestartSec = 5;
      };
    };

    paperless-broker = {
      unitConfig = {
        Description = "Paperless Valkey broker";
        After = ["network-online.target"];
        RequiresMountsFor = "/persist/paperless/broker";
      };
      containerConfig = {
        image = "docker.io/valkey/valkey:9.2.2-alpine";
        name = "paperless-broker";
        networks = ["paperless.network"];
        user = "406";
        group = "406";
        volumes = ["/persist/paperless/broker:/data"];
        exec = "valkey-server --appendonly yes";
        healthCmd = "valkey-cli ping";
        healthInterval = "10s";
        healthTimeout = "5s";
        healthRetries = 10;
        dropCapabilities = ["all"];
        noNewPrivileges = true;
      };
      serviceConfig = {
        RestartSec = 5;
      };
    };

    paperless = {
      unitConfig = {
        Description = "Paperless-ngx";
        After = [
          "network-online.target"
          "paperless-db.service"
          "paperless-broker.service"
        ];
        # The app is useless without its DB and broker; Requires keeps the
        # stack's lifecycle tied (user decision 2026-12-30, BookOrbit
        # precedent — deliberately NOT softened to Wants like the
        # open-webui→llama server-ops item).
        Requires = ["paperless-db.service" "paperless-broker.service"];
        RequiresMountsFor = "/persist/paperless";
      };
      containerConfig = {
        image = "ghcr.io/paperless-ngx/paperless-ngx:3.6.0";
        name = "paperless";
        networks = ["paperless.network" "caddy.network"];
        addHosts = ["auth.cookiegigi.com:192.168.1.49"];
        user = "404";
        group = "200";
        volumes = [
          "/persist/paperless/data:/usr/src/paperless/data"
          "/persist/paperless/media:/usr/src/paperless/media"
          "/persist/paperless/export:/usr/src/paperless/export"
          "/persist/paperless/consume:/usr/src/paperless/consume"
        ];
        environmentFiles = ["/run/secrets/paperless-app-env"];
        # Whole-drive ingest (docs/drive-ingest.md): the consume dir is fed
        # by the paperless-drive-ingest staging job with the mirror-relative
        # path preserved, so recursive consume turns the JD location into
        # tags. DELETE_DUPLICATES absorbs renames/moves (the doc is already
        # indexed by MD5) instead of retrying them forever; a true re-ingest
        # needs the paperless doc deleted + trash emptied first.
        environments = {
          PAPERLESS_REDIS = "redis://paperless-broker:6379";
          PAPERLESS_DBENGINE = "postgresql";
          PAPERLESS_DBHOST = "paperless-db";
          PAPERLESS_DBNAME = "paperless";
          PAPERLESS_DBUSER = "paperless";
          PAPERLESS_URL = "https://paperless.cookiegigi.com";
          PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
          PAPERLESS_ACCOUNT_ALLOW_SIGNUPS = "false";
          PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS = "false";
          PAPERLESS_SOCIAL_AUTO_SIGNUP = "false";
          PAPERLESS_DISABLE_REGULAR_LOGIN = "false";
          PAPERLESS_REDIRECT_LOGIN_TO_SSO = "false";
          PAPERLESS_TIME_ZONE = "Europe/Paris";
          PAPERLESS_OCR_LANGUAGE = "fra+eng";
          PAPERLESS_CONSUMER_RECURSIVE = "true";
          PAPERLESS_CONSUMER_SUBDIRS_AS_TAGS = "true";
          PAPERLESS_CONSUMER_DELETE_DUPLICATES = "true";
          TZ = "Europe/Paris";
        };
        dropCapabilities = ["all"];
        noNewPrivileges = true;
      };
      serviceConfig = {
        # DB + broker health waits, preserved from the raw quadlet: the app
        # must not start until postgres answers pg_isready and valkey pings.
        ExecStartPre = [
          "${pkgs.podman}/bin/podman wait --condition=healthy paperless-db"
          "${pkgs.podman}/bin/podman wait --condition=healthy paperless-broker"
        ];
        # Bounded like the immich-ML/llama incident fix: OCR batches (bulk
        # drive ingest, tesseract + archive versions) must never starve the
        # box — the 2026-12-17 whole-drive bulk run hit load ~200 and
        # starved sshd before these caps existed.
        CPUQuota = "400%";
        MemoryMax = "8G";
        RestartSec = 5;
        # Explicit: quadlet-nix defaults to 900; the raw unit bounded start
        # at 300 (bulk OCR can make the first start slow).
        TimeoutStartSec = 300;
      };
    };
  };
}
