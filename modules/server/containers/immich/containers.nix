{
  config,
  pkgs,
  ...
}: let
  prepareConfig = pkgs.writeShellScript "immich-prepare-config" ''
    set -eu
    umask 077
    ${pkgs.jq}/bin/jq -s '.[0] * .[1]' \
      ${config.sops.secrets."immich-settings".path} \
      ${config.sops.templates."immich-config.json".path} \
      > /run/immich-config/config.json
    ${pkgs.coreutils}/bin/chown immich:immich /run/immich-config/config.json
    ${pkgs.coreutils}/bin/chmod 0400 /run/immich-config/config.json
  '';
in {
  environment.etc = {
    "containers/systemd/immich-internal.network".text = ''
      [Network]
      NetworkName=immich-internal
      # Podman 5 blocks cross-bridge traffic only when both networks opt in.
      Options=isolate=true

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/immich.network".text = ''
      [Network]
      NetworkName=immich
      Options=isolate=true

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/immich-redis.container".text = ''
      [Unit]
      Description=Immich Redis (Valkey)
      After=network-online.target

      [Container]
      Image=docker.io/valkey/valkey:9.1.1
      ContainerName=immich-redis
      User=305
      Group=305
      Network=immich-internal.network
      HealthCmd=redis-cli ping || exit 1

      [Service]
      RestartSec=5
      Restart=always

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/immich-database.container".text = ''
      [Unit]
      Description=Immich Postgres
      After=network-online.target

      [Container]
      Image=ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0
      ContainerName=immich-database
      User=999
      Group=321
      GroupAdd=201
      Network=immich-internal.network
      Volume=/persist/immich/postgres:/var/lib/postgresql/data
      Volume=${config.sops.secrets."immich-db-password".path}:/run/secrets/immich-db-password:ro
      Environment=POSTGRES_USER=postgres
      Environment=POSTGRES_DB=immich
      Environment=POSTGRES_PASSWORD_FILE=/run/secrets/immich-db-password
      Environment=POSTGRES_INITDB_ARGS=--data-checksums
      ShmSize=128mb
      HealthCmd=pg_isready -U postgres -d immich || exit 1

      [Service]
      RestartSec=5
      Restart=always

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/immich-machine-learning.container".text = ''
      [Unit]
      Description=Immich Machine Learning
      After=network-online.target ai-stack.target
      # Enforced GPU exclusivity (2026-12-14): Conflicts makes ML and the
      # AI stack mutually exclusive at the systemd level — starting either
      # one stops the other before any CUDA initialization. This is the
      # exact freeze trigger from 2026-12-13 (both box freezes hit at ML's
      # first CUDA inference with llama's context resident) made
      # impossible; see modules/server/ai-stack.nix for the switch and the
      # immich-ml-restore timer that brings ML back when the stack goes
      # down.
      Conflicts=ai-stack.target

      [Container]
      Image=ghcr.io/immich-app/immich-machine-learning:v3.1.0-cuda
      ContainerName=immich-machine-learning
      User=300
      Group=300
      NoNewPrivileges=true
      DropCapability=all
      Network=immich-internal.network
      AddDevice=nvidia.com/gpu=all
      # GPU exclusivity (2026-12-13, user decision; enforced by systemd
      # 2026-12-14): the two box freezes both hit at ML's first CUDA
      # inference while llama + speaches (Whisper + Kokoro) held CUDA
      # contexts. ML is the boot-time sole CUDA process; the AI stack
      # takes over the GPU through the ownership switch, which stops this
      # unit first (Conflicts above): systemctl start ai-stack
      # If a scan still freezes in this config, the driver/GPU itself is
      # the culprit → revert to CPU-only ML (git log this file) + nvidia
      # driver update before any retry.
      Volume=/persist/immich/model-cache:/cache
      Environment=IMMICH_VERSION=v3
      Environment=IMMICH_LOG_LEVEL=log
      Environment=MACHINE_LEARNING_CACHE_FOLDER=/cache
      Environment=HOME=/cache
      HealthCmd=python3 healthcheck.py
      HealthInterval=30s
      HealthTimeout=10s
      HealthRetries=5
      HealthStartPeriod=120s

      [Service]
      # Ceilings stay even with the GPU: bound ML on either device (a CPU
      # fallback or a driver hiccup cannot take the box down).
      CPUQuota=400%
      MemoryMax=6G
      RestartSec=5
      Restart=always

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/immich-server.container".text = ''
      [Unit]
      Description=Immich Server
      After=network-online.target immich-redis.service immich-database.service immich-machine-learning.service
      Requires=immich-redis.service immich-database.service
      Wants=immich-machine-learning.service
      RequiresMountsFor=/srv/sync/80_PHOTOS /srv/sync/81_VIDEO

      [Container]
      Image=ghcr.io/immich-app/immich-server:v3.1.0
      ContainerName=immich-server
      User=300
      Group=300
      GroupAdd=201
      NoNewPrivileges=true
      DropCapability=all
      Network=immich-internal.network
      Network=immich.network
      AddHost=auth.cookiegigi.com:192.168.1.49
      # No GPU device: immich-server does no inference — ML runs in
      # immich-machine-learning (TODO: server GPU item).
      Volume=/persist/immich/library:/data
      Volume=/etc/localtime:/etc/localtime:ro
      Volume=/srv/sync/80_PHOTOS:/media/pictures:ro
      Volume=/srv/sync/81_VIDEO:/media/videos:ro
      Environment=DB_HOSTNAME=immich-database
      Environment=DB_USERNAME=postgres
      Environment=DB_DATABASE_NAME=immich
      Environment=DB_PASSWORD_FILE=/run/secrets/immich-db-password
      Volume=${config.sops.secrets."immich-db-password".path}:/run/secrets/immich-db-password:ro
      Environment=REDIS_HOSTNAME=immich-redis
      Environment=IMMICH_VERSION=v3
      Environment=IMMICH_MEDIA_LOCATION=/data
      Volume=/run/immich-config/config.json:/run/secrets/immich-config.json:ro
      Environment=IMMICH_CONFIG_FILE=/run/secrets/immich-config.json
      HealthCmd=immich-healthcheck
      HealthInterval=30s
      HealthTimeout=5s
      HealthRetries=5
      HealthStartPeriod=60s

      [Service]
      RuntimeDirectory=immich-config
      RuntimeDirectoryMode=0755
      ExecStartPre=${prepareConfig}
      # Hard caps: library scans / thumbnail generation are unbounded CPU+RAM
      # storms otherwise (see the 2026-12-13 incident note above).
      CPUQuota=400%
      MemoryMax=6G
      RestartSec=5
      Restart=always

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
