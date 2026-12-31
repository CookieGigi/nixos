_: {
  sops = {
    secrets = {
      # HuggingFace token for model downloads (llama: HF_TOKEN export in
      # containers/llama/container.nix shellInit + llama-model-download-all).
      # Group-readable by ai; single declaration — the llama module
      # doesn't repeat it.
      "hf-token" = {
        owner = "root";
        group = "ai";
        mode = "0440";
      };

      "opencode-server-password" = {
        owner = "cookiegigi";
        mode = "0400";
      };

      # bcrypt htpasswd for the restic REST server (restic-server.nix);
      # the service runs as the `restic` user, which must read it.
      "restic-htpasswd" = {
        sopsFile = ../../secrets/backup.yaml;
        owner = "restic";
        mode = "0400";
      };

      # Root-side retention for the append-only xps LAN repo
      # (restic-backup.nix → xps-restic-maintenance). Accepted trust
      # expansion 2026-12-31: server root can now decrypt the xps LAN and
      # cloud repos; automation requires the password for forget/prune.
      "restic-repo-password" = {
        sopsFile = ../../secrets/backup.yaml;
        owner = "root";
        mode = "0400";
      };

      # Filen CLI auth config (home: programs/filen-sync.nix → docs/
      # filen.md). The server is headless — no Secret Service for the
      # CLI's credentials crypto key — so the daemon authenticates from
      # this tmpfs copy via the data-dir symlink filen-sync.service
      # maintains. At rest it is only ever the age ciphertext here.
      "filen-auth-config" = {
        sopsFile = ../../secrets/filen.yaml;
        owner = "cookiegigi";
        mode = "0400";
      };

      # Server-side restic repo password (restic-backup.nix → docs/
      # server-backup.md). One password for BOTH server repos — the
      # local /backup/server-restic repo and the cloud copy in Filen
      # 90_BACKUPS/server-restic — deliberately a separate trust domain
      # from the xps repos (restic-repo-password in backup.yaml), so
      # rotation on either side never touches the other. The Bitwarden
      # copy is part of the runbook (docs/backup-secrets.md); without
      # it the server backups are unreadable by design.
      "server-restic-repo-password" = {
        sopsFile = ../../secrets/server-restic.yaml;
        owner = "root";
        mode = "0400";
      };

      # filen webdav proxy basic-auth credentials, shared with the xps
      # backup job (backup.yaml). Owner cookiegigi: the proxy unit runs
      # as that user (restic-backup.nix → webdavProxy); the root backup
      # script reads the same tmpfs copies for its rclone env.
      "filen-webdav-user" = {
        sopsFile = ../../secrets/backup.yaml;
        owner = "cookiegigi";
        mode = "0400";
      };
      "filen-webdav-pass" = {
        sopsFile = ../../secrets/backup.yaml;
        owner = "cookiegigi";
        mode = "0400";
      };
    };
  };
}
