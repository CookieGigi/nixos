{
  config,
  inputs,
  ...
}: {
  # IMAP passwords for the weekly mail backup (programs/backup.nix →
  # mbsync PassCmd). sops, not pass: the 03:00 timer cannot answer a
  # gpg pinentry (gpg.nix caps the agent cache at 2 h). Same deployment
  # shape as hf-token: decrypted at boot into tmpfs /run/secrets, 0400.
  sops.secrets = {
    "hf-token" = {
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
    "posteo-imap" = {
      sopsFile = ../../../secrets/mail.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
    "orange-imap" = {
      sopsFile = ../../../secrets/mail.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };

    # Weekly restic 3-2-1 backup (programs/backup.nix → restic-backup).
    # The repo password is the ONLY way to read either repo — keep a copy
    # in Bitwarden (docs/restic-backup.md). The webdav pass is plaintext:
    # the filen proxy needs it raw and the script derives rclone's
    # obscured form at runtime (`rclone obscure`).
    "restic-repo-password" = {
      sopsFile = ../../../secrets/backup.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
    "restic-rest-password" = {
      sopsFile = ../../../secrets/backup.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
    "filen-webdav-user" = {
      sopsFile = ../../../secrets/backup.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
    "filen-webdav-pass" = {
      sopsFile = ../../../secrets/backup.yaml;
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
  };

  home-manager.extraSpecialArgs = {inherit inputs;};

  home-manager.users.cookiegigi = {
    imports = [
      ./theme.nix
      ./packages.nix
      ./persistence.nix
      ./programs
      ./localization.nix
    ];

    home.stateVersion = "25.11";

    home.shell.enableZshIntegration = true;
  };
}
