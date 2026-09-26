{pkgs, ...}: {
  systemd.services.wger-secret = {
    description = "Create persistent wger database and signing secrets";
    wantedBy = ["multi-user.target"];
    after = ["local-fs.target"];
    serviceConfig = {
      Type = "oneshot";
      RequiresMountsFor = "/persist/wger";
    };
    script = ''
      set -euo pipefail
      umask 0077
      db_env=/persist/wger/db.env
      app_env=/persist/wger/app.env
      if [ ! -e "$db_env" ]; then
        password="$(${pkgs.openssl}/bin/openssl rand -hex 32)"
        printf 'POSTGRES_PASSWORD=%s\n' "$password" > "$db_env"
      fi
      if [ ! -e "$app_env" ]; then
        password="$(${pkgs.coreutils}/bin/cut -d= -f2 "$db_env")"
        printf 'SECRET_KEY=%s\nPS_DATABASE_URI=postgres://wger:%s@wger-db:5432/wger\n' \
          "$(${pkgs.openssl}/bin/openssl rand -hex 48)" "$password" > "$app_env"
      fi
      ${pkgs.coreutils}/bin/chmod 0600 "$db_env" "$app_env"
    '';
  };

  environment.etc = {
    "containers/systemd/wger.network".text = ''
      [Network]
      NetworkName=wger-internal
      Options=isolate=true
    '';

    "containers/systemd/wger-proxy.network".text = ''
      [Network]
      NetworkName=wger-proxy
      Options=isolate=true
    '';

    "containers/systemd/wger-db.container".text = ''
      [Unit]
      Description=wger PostgreSQL
      After=network-online.target wger-secret.service
      Requires=wger-secret.service
      RequiresMountsFor=/persist/wger/postgres

      [Container]
      Image=docker.io/library/postgres:15-alpine
      ContainerName=wger-db
      Network=wger.network
      User=414
      Group=414
      Volume=/persist/wger/postgres:/var/lib/postgresql/data
      Mount=type=tmpfs,destination=/var/run/postgresql,tmpfs-mode=0770,U=true
      EnvironmentFile=/persist/wger/db.env
      Environment=POSTGRES_USER=wger
      Environment=POSTGRES_DB=wger
      Environment=PGDATA=/var/lib/postgresql/data/pgdata
      HealthCmd=pg_isready -h localhost -U wger -d wger
      HealthInterval=10s
      HealthTimeout=5s
      HealthRetries=10
      HealthStartPeriod=30s
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/wger-cache.container".text = ''
      [Unit]
      Description=wger Redis cache and broker
      After=network-online.target
      RequiresMountsFor=/persist/wger/redis

      [Container]
      Image=docker.io/valkey/valkey:9-alpine
      ContainerName=wger-cache
      Network=wger.network
      User=415
      Group=415
      Volume=/persist/wger/redis:/data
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

    "containers/systemd/wger.container".text = ''
      [Unit]
      Description=wger workout manager
      After=network-online.target wger-db.service wger-cache.service wger-secret.service
      Requires=wger-db.service wger-cache.service wger-secret.service
      RequiresMountsFor=/persist/wger/media /persist/wger/static

      [Container]
      Image=docker.io/wger/server:2.7.0
      ContainerName=wger
      Network=wger.network
      Network=wger-proxy.network
      User=1000
      Group=1000
      UIDMap=0:0:1
      UIDMap=1000:413:1
      GIDMap=0:0:1
      GIDMap=1000:413:1
      Volume=/persist/wger/media:/home/wger/media
      Volume=/persist/wger/static:/home/wger/static
      EnvironmentFile=/persist/wger/app.env
      Environment=SITE_URL=https://wger.cookiegigi.com
      Environment=TIME_ZONE=Europe/Paris
      Environment=POSTGRES_USER=wger
      Environment=POSTGRES_DB=wger
      Environment=DJANGO_CACHE_BACKEND=django_redis.cache.RedisCache
      Environment=DJANGO_CACHE_LOCATION=redis://wger-cache:6379/1
      Environment=DJANGO_CACHE_CLIENT_CLASS=django_redis.client.DefaultClient
      Environment=CELERY_BROKER=redis://wger-cache:6379/2
      Environment=CELERY_BACKEND=redis://wger-cache:6379/2
      Environment=USE_CELERY=True
      Environment=ALLOW_REGISTRATION=False
      Environment=DJANGO_DEBUG=False
      Environment=WGER_USE_GUNICORN=True
      Environment=DJANGO_PERFORM_MIGRATIONS=True
      Environment=DJANGO_COLLECTSTATIC_ON_STARTUP=True
      Environment=X_FORWARDED_PROTO_HEADER_SET=True
      Environment=TZ=Europe/Paris
      HealthCmd=wget --no-verbose --tries=1 -O /dev/null http://localhost:8000/api/v2/version/
      HealthInterval=10s
      HealthTimeout=5s
      HealthRetries=5
      HealthStartPeriod=300s
      DropCapability=all
      NoNewPrivileges=true
      StopTimeout=60

      [Service]
      ExecStartPre=${pkgs.podman}/bin/podman wait --condition=healthy wger-db
      ExecStartPre=${pkgs.podman}/bin/podman wait --condition=healthy wger-cache
      Restart=always
      RestartSec=5
      TimeoutStartSec=360

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/wger-worker.container".text = ''
      [Unit]
      Description=wger Celery worker
      After=wger.service
      Requires=wger.service
      RequiresMountsFor=/persist/wger/media

      [Container]
      Image=docker.io/wger/server:2.7.0
      ContainerName=wger-worker
      Network=wger.network
      User=1000
      Group=1000
      UIDMap=0:0:1
      UIDMap=1000:413:1
      GIDMap=0:0:1
      GIDMap=1000:413:1
      Exec=/start-worker
      Volume=/persist/wger/media:/home/wger/media
      EnvironmentFile=/persist/wger/app.env
      Environment=POSTGRES_USER=wger
      Environment=POSTGRES_DB=wger
      Environment=DJANGO_CACHE_BACKEND=django_redis.cache.RedisCache
      Environment=DJANGO_CACHE_LOCATION=redis://wger-cache:6379/1
      Environment=DJANGO_CACHE_CLIENT_CLASS=django_redis.client.DefaultClient
      Environment=CELERY_BROKER=redis://wger-cache:6379/2
      Environment=CELERY_BACKEND=redis://wger-cache:6379/2
      Environment=USE_CELERY=True
      Environment=TZ=Europe/Paris
      Environment=SITE_URL=https://wger.cookiegigi.com
      Environment=TIME_ZONE=Europe/Paris
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      ExecStartPre=${pkgs.podman}/bin/podman wait --condition=healthy wger
      Restart=always
      RestartSec=5
      TimeoutStartSec=360

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/wger-beat.container".text = ''
      [Unit]
      Description=wger Celery beat
      After=wger-worker.service
      Requires=wger-worker.service
      RequiresMountsFor=/persist/wger/beat

      [Container]
      Image=docker.io/wger/server:2.7.0
      ContainerName=wger-beat
      Network=wger.network
      User=1000
      Group=1000
      UIDMap=0:0:1
      UIDMap=1000:413:1
      GIDMap=0:0:1
      GIDMap=1000:413:1
      Exec=/start-beat
      Volume=/persist/wger/beat:/home/wger/beat
      EnvironmentFile=/persist/wger/app.env
      Environment=POSTGRES_USER=wger
      Environment=POSTGRES_DB=wger
      Environment=DJANGO_CACHE_BACKEND=django_redis.cache.RedisCache
      Environment=DJANGO_CACHE_LOCATION=redis://wger-cache:6379/1
      Environment=DJANGO_CACHE_CLIENT_CLASS=django_redis.client.DefaultClient
      Environment=CELERY_BROKER=redis://wger-cache:6379/2
      Environment=CELERY_BACKEND=redis://wger-cache:6379/2
      Environment=USE_CELERY=True
      Environment=TZ=Europe/Paris
      Environment=SITE_URL=https://wger.cookiegigi.com
      Environment=TIME_ZONE=Europe/Paris
      DropCapability=all
      NoNewPrivileges=true

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
