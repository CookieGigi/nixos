{pkgs, ...}: let
  # ── Weekly restic 3-2-1 backup of the server's own state ──────────────
  # (docs/server-backup.md) ──
  # The xps twin is modules/home/cookiegigi/programs/backup.nix →
  # docs/restic-backup.md. This module also owns root-side retention for
  # that job's append-only LAN repo (/backup/xps-restic/xps); the xps client can
  # no longer prune it through REST.
  # This is the system-level mirror for the data only the server holds, which
  # no user unit can read (app state under /persist is owned by service users):
  #   Copy 1: the live tree (NVMe /persist)
  #   Copy 2: /backup/server-restic on the HDD cold tier — same box,
  #           second medium; survives NVMe death (the inverse of the
  #           xps job, whose copy 2 is this box's HDD)
  #   Copy 3: rclone:FILEN:90_BACKUPS/server-restic on the Filen drive —
  #           the offsite copy, reached exactly like xps reaches its
  #           cloud repo: a localhost `filen webdav` proxy + rclone's
  #           webdav backend. `restic copy` replicates local → cloud so
  #           only missing blobs ride the uplink.
  # /media is deliberately NOT in the set: the 2026-12-13 dedup audit
  # (sha256 both sides) found 81.22 GiB of it byte-identical to the
  # Filen drive and the rest (a 39.8 GiB album zip) 99.92% identical;
  # the stragglers were migrated into the JD tree and the zip deleted.
  # It already has three copies (cloud + both local mirrors). Since the
  # 2026-12-17 retirement (docs/drive-ingest.md) the tree holds only
  # /media/ai — re-downloadable llama weights (see the exclude below).
  # Paperless originals left /media for /persist/paperless/media, so
  # they ride this job as ordinary app state (+~1.3 GiB with the
  # whole-drive ingest corpus and its OCR archive versions).
  #
  # ── Monitoring (same contract as docs/backup-monitoring.md) ──────────
  # One writer per file: server-restic.json ← backupState only,
  # events.log append-only (transition-only lines, single-write appends
  # are atomic). The headless host has no toast surface — instead every
  # state change rewrites the node-exporter textfile metric that
  # prometheus scrapes every 30 s (modules/server/monitoring.nix), so
  # the metrics ARE the freshness check; grafana/quickshell alert
  # wiring can be added later without touching this job.
  stateDir = "/persist/backups/backup-monitor";
  # rest-server's dataDir is the parent; the REST URL /xps selects this
  # subrepository (confirmed in handlers.go and live HEAD /xps/config vs /config).
  xpsRepoDir = "/backup/xps-restic/xps";
  # xps's backup uses 1901 on its own loopback; keeping the ports
  # distinct makes shared runbooks unambiguous about which proxy.
  webdavPort = "1902";

  backupState = pkgs.writeShellScript "backup-state" ''
    set -u
    # Callers use different repo-sharing umasks; keep monitor state private.
    # Metric files are explicitly chmod 0644 for the collector below.
    umask 077
    export PATH="${pkgs.bash}/bin:${pkgs.coreutils}/bin:${pkgs.jq}/bin"
    state_dir="${stateDir}"
    events="$state_dir/events.log"
    cmd="''${1:-}"
    job="''${2:-}"
    if [ -z "$cmd" ] || [ -z "$job" ]; then
      echo "usage: backup-state {start|finish|emit} <job> [status] [detail]" >&2
      exit 64
    fi
    mkdir -p "$state_dir" /run/node-exporter
    state="$state_dir/$job.json"
    now=$(date +%s)
    fresh='{"status":"unknown","started_at":null,"finished_at":null,"duration_s":null,"last_success_ts":null,"consecutive_failures":0,"last_error":null}'
    cur=$(cat "$state" 2>/dev/null || true)
    if [ -z "$cur" ] || ! jq -e . >/dev/null 2>&1 <<<"$cur"; then cur="$fresh"; fi

    # Mirror the job state into the node-exporter textfile dir so
    # prometheus (textfile collector, 30 s scrape) exposes freshness.
    # Atomic tmp+mv, 0644 for the collector. server-restic keeps backup.prom;
    # additional jobs use backup-<job>.prom so writers never overwrite each
    # other's series. The gauge label is
    # job_name, NOT job: prometheus reserves job/instance for the
    # scrape (honor_labels=false) and silently renames a textfile
    # `job` label to exported_job — found live 2026-12-17 when the
    # backup_stale rule's {job="server-restic"} matcher matched zero
    # series and the alert sat in noData. job_name survives ingestion
    # verbatim, so the rule (and future dashboards) can match on it.
    write_metrics() {
      st=$(jq -r '.status // "unknown"' "$state" 2>/dev/null || echo unknown)
      last=$(jq -r '.last_success_ts // 0' "$state" 2>/dev/null || echo 0)
      cf=$(jq -r '.consecutive_failures // 0' "$state" 2>/dev/null || echo 0)
      dur=$(jq -r '.duration_s // 0' "$state" 2>/dev/null || echo 0)
      running=0
      [ "$st" = "running" ] && running=1
      prom_file="/run/node-exporter/backup.prom"
      if [ "$job" != "server-restic" ]; then
        prom_file="/run/node-exporter/backup-$job.prom"
      fi
      tmp=$(mktemp "$prom_file.XXXXXX")
      {
        printf '# HELP homelab_backup_last_success_timestamp_seconds Unix ts of the last successful backup run.\n'
        printf '# TYPE homelab_backup_last_success_timestamp_seconds gauge\n'
        printf 'homelab_backup_last_success_timestamp_seconds{job_name="%s"} %s\n' "$job" "$last"
        printf '# HELP homelab_backup_consecutive_failures Consecutive failed runs.\n'
        printf '# TYPE homelab_backup_consecutive_failures gauge\n'
        printf 'homelab_backup_consecutive_failures{job_name="%s"} %s\n' "$job" "$cf"
        printf '# HELP homelab_backup_running 1 while the backup unit is running.\n'
        printf '# TYPE homelab_backup_running gauge\n'
        printf 'homelab_backup_running{job_name="%s"} %s\n' "$job" "$running"
        printf '# HELP homelab_backup_last_duration_seconds Wall-clock duration of the last finished run.\n'
        printf '# TYPE homelab_backup_last_duration_seconds gauge\n'
        printf 'homelab_backup_last_duration_seconds{job_name="%s"} %s\n' "$job" "$dur"
      } > "$tmp"
      chmod 0644 "$tmp"
      mv "$tmp" "$prom_file"
    }

    if [ "$cmd" = "start" ]; then
      tmp="$state.$now.tmp"
      jq --argjson now "$now" '.status="running" | .started_at=$now | .finished_at=null | .duration_s=null' \
        <<<"$cur" > "$tmp" 2>/dev/null && mv "$tmp" "$state" || rm -f "$tmp"
      write_metrics
      exit 0
    fi

    # Boot-time re-emit (backup-metrics-emit.service): /run is tmpfs, so
    # backup.prom vanishes at every reboot and the gauges would be absent
    # until the next Sat 06:00 transition. Pure mirror of the persisted
    # state — except one reconciliation: a persisted "running" with no
    # live run means the box died mid-run (systemd kill bypasses the EXIT
    # trap), and the phantom would mirror homelab_backup_running 1 for up
    # to a week. Record the interrupted run as a real failure via the
    # finish path (failures+1, events.log, metrics), unless the run is
    # genuinely in flight — the Persistent timer fires missed Saturdays
    # at boot, and a Type=oneshot unit is "activating" its whole run.
    if [ "$cmd" = "emit" ]; then
      case "$job" in
        server-restic) unit=server-restic-backup.service ;;
        xps-restic-maintenance) unit=xps-restic-maintenance.service ;;
        *) unit="$job.service" ;;
      esac
      ustate=$(${pkgs.systemd}/bin/systemctl is-active "$unit" 2>/dev/null || true)
      if [ "$(jq -r '.status // "unknown"' "$state" 2>/dev/null || echo unknown)" = "running" ]; then
        case "$ustate" in
          active | activating) ;; # genuine run — mirror it
          "") ;; # can't tell — mirror, never invent a failure
          *) exec "$0" finish "$job" fail "interrupted by reboot" ;;
        esac
      fi
      write_metrics
      exit 0
    fi

    status="''${3:-}"
    detail="''${4:-}"
    case "$status" in
      ok | warn | fail | waiting) ;;
      *) echo "backup-state: unknown status '$status'" >&2; status="fail" ;;
    esac
    old_cf=$(jq -r '.consecutive_failures // 0' <<<"$cur" 2>/dev/null || echo 0)
    new_cf="$old_cf"
    case "$status" in
      ok | warn) new_cf=0 ;;
      fail) new_cf=$((old_cf + 1)) ;;
      waiting) : ;;
    esac
    duration=$(jq -r --argjson now "$now" 'if .started_at != null then ($now - .started_at) else 0 end' \
      <<<"$cur" 2>/dev/null || echo 0)
    tmp="$state.$now.tmp"
    jq --arg s "$status" --arg err "$detail" --argjson now "$now" \
      --argjson cf "$new_cf" --argjson dur "$duration" \
      '.status=$s | .finished_at=$now | .duration_s=$dur
       | .last_success_ts = (if ($s == "ok" or $s == "warn") then $now else .last_success_ts end)
       | .consecutive_failures=$cf
       | .last_error = (if $s == "fail" then (if $err == "" then "unit failed (see journal)" else $err end) else null end)' \
      <<<"$cur" > "$tmp" 2>/dev/null && mv "$tmp" "$state" || rm -f "$tmp"

    prev_st=$(jq -r '.status // empty' <<<"$cur" 2>/dev/null || true)
    if [ "$status" = "ok" ] || [ "$status" = "warn" ] || [ "$status" != "$prev_st" ]; then
      event="$status ''${duration}s"
      if [ -n "$detail" ]; then event="$event $detail"; fi
      printf '%s %s %s\n' "$(date -Is)" "$job" "$event" >> "$events"
    fi
    write_metrics
    exit 0
  '';

  resticExcludes = pkgs.writeText "restic-excludes-server" ''
    # The Filen cloud mirror — three copies exist (cloud + both live
    # mirrors), and its VERSIONED copy already rides the xps job, whose
    # LAN repo physically lives on this very HDD (docs/restic-backup.md).
    # Decision 2026-12-13, drive-first ingest review: keep the server
    # set lean (~123G logical) — the apps read the mirror, the xps repo
    # restores it.
    home/cookiegigi/Sync
    # Re-downloadable model weights (models.nix downloaders; speaches /
    # immich ML caches)
    var/lib/llama-cpp
    speaches/cache
    immich/model-cache
    # Regenerable transcode / artwork cache
    jellyfin/cache
    # Paperless consume staging — transient by design: the drive keeps
    # the source, paperless moves what it ingests into media/documents
    paperless/consume
    # Scratch space (matches any path segment named tmp)
    tmp
  '';

  # The localhost webdav proxy for the cloud phase. Runs as cookiegigi
  # (User= on the unit) so the CLI uses the data dir that
  # filen-sync.service keeps authenticated — its ExecStartPre maintains
  # the sops auth-config symlink in ~/.config/filen-cli (docs/filen.md
  # bring-up). --w-user/--w-password are the proxy's own basic-auth
  # credentials (sops filen-webdav-user/pass, shared with the xps job),
  # NOT Filen account credentials.
  webdavProxy = pkgs.writeShellScript "filen-webdav-proxy" ''
    exec ${pkgs.filen-cli}/bin/filen webdav \
      --w-user "$(cat /run/secrets/filen-webdav-user)" \
      --w-password "$(cat /run/secrets/filen-webdav-pass)" \
      --w-hostname 127.0.0.1 --w-port ${webdavPort}
  '';

  resticScript = pkgs.writeShellScript "server-restic-backup" ''
    # Phase order mirrors the xps job: local snapshot first (never
    # depends on the network), cloud copy second. Any phase failure
    # fails the unit (hourly retry) but the local repo keeps the new
    # snapshot either way.
    umask 077
    export PATH="${pkgs.bash}/bin:${pkgs.coreutils}/bin:${pkgs.restic}/bin:${pkgs.rclone}/bin"
    set -euo pipefail
    err_msg=""
    die() {
      err_msg="$*"
      echo "server-restic-backup: $*" >&2
      exit 1
    }
    # The trap stops the proxy even on failure paths; the EXIT trap
    # records the real result into the monitor state (a systemd kill
    # bypasses it — the leftover "running" state is visible via the
    # homelab_backup_running metric).
    trap 'rc=$?
      ${pkgs.systemd}/bin/systemctl stop filen-webdav-proxy.service 2>/dev/null || true
      st=fail
      if [ "$rc" -eq 0 ]; then st=ok; fi
      ${backupState} finish server-restic "$st" "$err_msg" || true
    ' EXIT
    ${backupState} start server-restic

    export RESTIC_PASSWORD_FILE=/run/secrets/server-restic-repo-password

    # System services have neither $HOME nor $XDG_CACHE_HOME — restic
    # needs a cache dir for its chunk index and died on exactly this on
    # the first live run (journal 2026-12-13 08:30, "unable to locate
    # cache directory"). The /data hot-cache tier is persistent across
    # boots (fast weekly re-scans), outside /persist (never lands in the
    # backup set) and regenerable.
    mkdir -p /data/cache/server-restic
    export RESTIC_CACHE_DIR=/data/cache/server-restic

    # ── Phase 1: local repo on the HDD cold tier. First run inits the
    # repo; a wrong password fails loudly here. ──
    export RESTIC_REPOSITORY=/backup/server-restic
    # `restic cat config` is the repo-exists probe: it succeeds on any
    # valid repo, empty included. `restic snapshots` (the xps idiom)
    # exits 1 on a valid-but-empty repo — found live when the retry
    # after the failed first run would have re-inited the existing
    # repo and died.
    restic cat config >/dev/null 2>&1 || restic init \
      || die "restic init/repo check failed (local repo)"
    restic backup /persist --exclude-file ${resticExcludes} \
      || die "restic backup failed (local repo)"
    restic forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune \
      || die "restic forget/prune failed (local repo)"

    # ── Phase 2: cloud copy through the localhost `filen webdav`
    # proxy (own unit, started/stopped around this phase). ──
    ${pkgs.systemd}/bin/systemctl start filen-webdav-proxy.service \
      || die "could not start filen-webdav-proxy.service"
    up=0
    for _ in $(seq 60); do
      if timeout 2 bash -c "exec 3<>/dev/tcp/127.0.0.1/${webdavPort}" 2>/dev/null; then
        up=1
        break
      fi
      sleep 1
    done
    if [ "$up" != 1 ]; then
      die "filen webdav proxy did not come up in 60s"
    fi

    wd_user=$(cat /run/secrets/filen-webdav-user)
    wd_pass=$(cat /run/secrets/filen-webdav-pass)
    export RCLONE_CONFIG_FILEN_TYPE=webdav
    export RCLONE_CONFIG_FILEN_URL="http://127.0.0.1:${webdavPort}"
    export RCLONE_CONFIG_FILEN_VENDOR=other
    export RCLONE_CONFIG_FILEN_USER="$wd_user"
    export RCLONE_CONFIG_FILEN_PASS="$(rclone obscure "$wd_pass")"

    # Cloud repo first, secondary-repo env second: restic rejects
    # --from-* for anything but `copy` (xps rehearsal finding), so the
    # ensure-init / forget / prune / check commands must not see it.
    export RESTIC_REPOSITORY="rclone:FILEN:90_BACKUPS/server-restic"
    restic cat config >/dev/null 2>&1 || restic init \
      || die "restic init/repo check failed (cloud repo)"

    # restic copy takes the SOURCE password from
    # RESTIC_FROM_PASSWORD_FILE — the global RESTIC_PASSWORD_FILE does
    # not cover it (xps rehearsal finding).
    export RESTIC_FROM_REPOSITORY=/backup/server-restic
    export RESTIC_FROM_PASSWORD_FILE=/run/secrets/server-restic-repo-password
    restic copy || die "restic copy to cloud repo failed"
    unset RESTIC_FROM_REPOSITORY RESTIC_FROM_PASSWORD_FILE
    restic forget --keep-weekly 8 --keep-monthly 12 \
      || die "restic forget failed (cloud repo)"

    # ── Monthly-ish housekeeping (first run of the month): prune the
    # cloud repo (WebDAV prune rewrites packs — slow, but Saturday
    # 06:00 is free time) and integrity-check both repos. ──
    if [ "$(date +%d)" -le 07 ]; then
      restic prune || die "restic prune failed (cloud repo)"
      restic check || die "restic check failed (cloud repo)"
      export RESTIC_REPOSITORY=/backup/server-restic
      restic check || die "restic check failed (local repo)"
    fi

    ${pkgs.systemd}/bin/systemctl stop filen-webdav-proxy.service || true
    echo "server-restic-backup: done"
  '';

  # Root-side retention for the xps LAN repo. The xps client writes through
  # append-only REST and cannot delete snapshots; this direct local path is
  # the only automated forget/prune route (docs/restic-backup.md). The repo
  # password is deliberately deployed only to root on the server, which means
  # server root can decrypt the xps backups (accepted 2026-12-31 tradeoff).
  xpsResticMaintenance = pkgs.writeShellScript "xps-restic-maintenance" ''
    # restic local derives 0660/0770 from the group-readable repo config;
    # root:restic keeps new files accessible to the REST service.
    umask 007
    export PATH="${pkgs.bash}/bin:${pkgs.coreutils}/bin:${pkgs.restic}/bin"
    set -euo pipefail
    err_msg=""
    die() {
      err_msg="$*"
      echo "xps-restic-maintenance: $*" >&2
      exit 1
    }
    trap 'rc=$?
      st=fail
      if [ "$rc" -eq 0 ]; then st=ok; fi
      ${backupState} finish xps-restic-maintenance "$st" "$err_msg" || true
    ' EXIT
    ${backupState} start xps-restic-maintenance

    export RESTIC_PASSWORD_FILE=/run/secrets/restic-repo-password
    export RESTIC_REPOSITORY=${xpsRepoDir}
    export RESTIC_CACHE_DIR=/data/cache/xps-restic-maintenance
    mkdir -p "$RESTIC_CACHE_DIR"

    # Never initialize this repo from the maintenance side: xps owns creation.
    restic cat config >/dev/null 2>&1 \
      || die "xps LAN repo is missing or unreadable; refusing to init it"
    restic forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune \
      || die "xps LAN forget/prune failed"
    if [ "$(date +%d)" -le 07 ]; then
      restic check || die "xps LAN check failed"
    fi
    echo "xps-restic-maintenance: done"
  '';
in {
  systemd.services = {
    # Localhost webdav proxy for the cloud phase — started and stopped
    # by the backup script (and its EXIT trap), never wanted at boot.
    # User= reuses the filen-sync-maintained auth state (see
    # webdavProxy). Left over after a systemd kill it is harmless:
    # localhost-only behind its own basic auth.
    filen-webdav-proxy = {
      description = "Local filen webdav proxy for the restic cloud phase";
      wantedBy = [];
      serviceConfig = {
        User = "cookiegigi";
        Type = "simple";
        ExecStart = webdavProxy;
        Restart = "no";
      };
    };

    # Re-emit both backup job gauges at boot: /run is tmpfs, so the prom
    # files (written only on job transitions) are absent after every reboot
    # until the next weekly run — the Grafana stale alerts need the series
    # right after boot. Each job keeps its own file: backup.prom for
    # server-restic, backup-xps-restic-maintenance.prom for LAN retention.
    # Emit also reconciles a stale "running" left by a mid-run power loss
    # (see the emit branch in backup-state). Idempotent: a pure rewrite of
    # the same gauges the transitions write.
    backup-metrics-emit = {
      description = "Re-emit backup gauges from persisted state";
      wantedBy = ["multi-user.target"];
      # The state dir lives on /persist — never emit before the mount.
      unitConfig.RequiresMountsFor = stateDir;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = [
          "${backupState} emit server-restic"
          "${backupState} emit xps-restic-maintenance"
        ];
        # Insurance: a failed emit must not leave the series absent
        # until the next weekly run.
        Restart = "on-failure";
        RestartSec = "30";
      };
    };

    # Root-side retention for the append-only xps LAN repo. This direct
    # local path is deliberately separate from the unprivileged REST client.
    # Group=restic + UMask=0007 keeps root-created files accessible to the
    # REST user without giving that user the root-only repo password.
    xps-restic-maintenance = {
      description = "Weekly retention for the append-only xps LAN repo (docs/restic-backup.md)";
      # Retry hourly forever: a locked repo or temporary IO error must not
      # disable retention until the following week.
      unitConfig.StartLimitIntervalSec = 0;
      unitConfig.RequiresMountsFor = "${xpsRepoDir} ${stateDir} /data/cache";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = xpsResticMaintenance;
        User = "root";
        Group = "restic";
        UMask = "0007";
        TimeoutStartSec = "24h";
        Restart = "on-failure";
        RestartSec = "1h";
        Nice = 10;
        IOSchedulingClass = "best-effort";
        IOSchedulingPriority = 7;
      };
    };

    # Weekly backup (see the let-bindings above for the design and
    # docs/server-backup.md for the runbook). System-level on purpose:
    # the backup set is /persist app state owned by the service users.
    server-restic-backup = {
      description = "Weekly restic 3-2-1 backup of /persist (docs/server-backup.md)";
      # Hourly retry forever on failure — the offsite copy must not
      # stay a week behind because of one flaky proxy start.
      unitConfig.StartLimitIntervalSec = 0;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = resticScript;
        # First run pushes ~21 GiB to the HDD repo and as much again to
        # Filen (uplink-bound); weekly runs are incremental.
        TimeoutStartSec = "24h";
        Restart = "on-failure";
        RestartSec = "1h";
        Nice = 10;
        IOSchedulingClass = "best-effort";
        IOSchedulingPriority = 7;
      };
    };
  };

  systemd.timers = {
    server-restic-backup = {
      description = "Weekly restic backup of /persist (HDD repo + Filen cloud copy)";
      wantedBy = ["timers.target"];
      timerConfig = {
        # Saturday 06:00, offset from the xps job (Sun 04:15) so the two
        # cloud phases never compete for the uplink; persistent so a
        # powered-off server catches up on boot.
        OnCalendar = "Sat 06:00";
        Persistent = true;
      };
    };

    xps-restic-maintenance = {
      description = "Weekly retention for the append-only xps LAN repo";
      wantedBy = ["timers.target"];
      timerConfig = {
        # After the xps Sun 04:15 backup and offset from the server's own
        # Sat 06:00 job. A long xps run holds the restic lock, so this job
        # fails and retries hourly rather than pruning concurrently.
        OnCalendar = "Sun 06:30";
        Persistent = true;
      };
    };
  };
}
