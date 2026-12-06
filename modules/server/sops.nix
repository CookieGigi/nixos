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
    };
  };
}
