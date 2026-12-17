{pkgs, ...}: {
  environment.etc = {
    "containers/systemd/paperless.network".text = ''
      [Network]
      NetworkName=paperless
    '';

    "containers/systemd/paperless-db.container".text = ''
      [Unit]
      Description=Paperless PostgreSQL
      After=network-online.target
      RequiresMountsFor=/persist/paperless/postgres

      [Container]
      Image=docker.io/library/postgres:18.7
      ContainerName=paperless-db
      Network=paperless.network
      User=405
      Group=405
      Volume=/persist/paperless/postgres:/var/lib/postgresql
      Mount=type=tmpfs,destination=/var/run/postgresql,tmpfs-mode=0770,U=true
      EnvironmentFile=/run/secrets/paperless-db-env
      Environment=POSTGRES_USER=paperless
      Environment=POSTGRES_DB=paperless
      Environment=PGDATA=/var/lib/postgresql/18/docker
      HealthCmd=pg_isready -U paperless -d paperless
      HealthInterval=10s
      HealthTimeout=5s
      HealthRetries=10
      HealthStartPeriod=20s
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/paperless-broker.container".text = ''
      [Unit]
      Description=Paperless Valkey broker
      After=network-online.target
      RequiresMountsFor=/persist/paperless/broker

      [Container]
      Image=docker.io/valkey/valkey:9.2.2-alpine
      ContainerName=paperless-broker
      Network=paperless.network
      User=406
      Group=406
      Volume=/persist/paperless/broker:/data
      Exec=valkey-server --appendonly yes
      HealthCmd=valkey-cli ping
      HealthInterval=10s
      HealthTimeout=5s
      HealthRetries=10
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/paperless.container".text = ''
      [Unit]
      Description=Paperless-ngx
      After=network-online.target paperless-db.service paperless-broker.service
      Requires=paperless-db.service paperless-broker.service
      RequiresMountsFor=/persist/paperless

      [Container]
      Image=ghcr.io/paperless-ngx/paperless-ngx:3.6.0
      ContainerName=paperless
      Network=paperless.network
      Network=caddy.network
      AddHost=auth.cookiegigi.com:192.168.1.49
      User=404
      Group=200
      Volume=/persist/paperless/data:/usr/src/paperless/data
      Volume=/persist/paperless/media:/usr/src/paperless/media
      Volume=/persist/paperless/export:/usr/src/paperless/export
      Volume=/persist/paperless/consume:/usr/src/paperless/consume
      EnvironmentFile=/run/secrets/paperless-app-env
      Environment=PAPERLESS_REDIS=redis://paperless-broker:6379
      Environment=PAPERLESS_DBENGINE=postgresql
      Environment=PAPERLESS_DBHOST=paperless-db
      Environment=PAPERLESS_DBNAME=paperless
      Environment=PAPERLESS_DBUSER=paperless
      Environment=PAPERLESS_URL=https://paperless.cookiegigi.com
      Environment=PAPERLESS_APPS=allauth.socialaccount.providers.openid_connect
      Environment=PAPERLESS_ACCOUNT_ALLOW_SIGNUPS=false
      Environment=PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=false
      Environment=PAPERLESS_SOCIAL_AUTO_SIGNUP=false
      Environment=PAPERLESS_DISABLE_REGULAR_LOGIN=false
      Environment=PAPERLESS_REDIRECT_LOGIN_TO_SSO=false
      Environment=PAPERLESS_TIME_ZONE=Europe/Paris
      Environment=PAPERLESS_OCR_LANGUAGE=fra+eng
      # Whole-drive ingest (docs/drive-ingest.md): the consume dir is fed
      # by the paperless-drive-ingest staging job with the mirror-relative
      # path preserved, so recursive consume turns the JD location into
      # tags. DELETE_DUPLICATES absorbs renames/moves (the doc is already
      # indexed by MD5) instead of retrying them forever; a true re-ingest
      # needs the paperless doc deleted + trash emptied first.
      Environment=PAPERLESS_CONSUMER_RECURSIVE=true
      Environment=PAPERLESS_CONSUMER_SUBDIRS_AS_TAGS=true
      Environment=PAPERLESS_CONSUMER_DELETE_DUPLICATES=true
      Environment=TZ=Europe/Paris
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      ExecStartPre=${pkgs.podman}/bin/podman wait --condition=healthy paperless-db
      ExecStartPre=${pkgs.podman}/bin/podman wait --condition=healthy paperless-broker
      # Bounded like the immich-ML/llama incident fix: OCR batches (bulk
      # drive ingest, tesseract + archive versions) must never starve the
      # box — the 2026-12-17 whole-drive bulk run hit load ~200 and
      # starved sshd before these caps existed.
      CPUQuota=400%
      MemoryMax=8G
      Restart=always
      RestartSec=5
      TimeoutStartSec=300

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
