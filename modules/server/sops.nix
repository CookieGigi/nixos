_: {
  sops = {
    secrets = {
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
    };
  };
}
