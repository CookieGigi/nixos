{
  config,
  inputs,
  ...
}: {
  # IMAP passwords for the weekly mail backup (programs/backup.nix →
  # mbsync PassCmd). sops, not pass: the 03:00 timer cannot answer a
  # gpg pinentry (gpg.nix caps the agent cache at 2 h). Decrypted at
  # boot into tmpfs /run/secrets, 0400.
  sops.secrets = {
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
    # in Bitwarden (docs/restic-backup.md).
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

    # Filen CLI auth config for the restic cloud phase (programs/
    # backup.nix → restic-backup): rclone's native filen backend
    # authenticates with the email + password + apiKey fields of this
    # blob (the SDK derives the account master key from the password;
    # the apiKey replaces the interactive login). Same blob the
    # server's filen-sync daemon uses (secrets/filen.yaml) — deployed
    # under a different name so the desktop CLI's
    # .filen-cli-auth-config symlink (programs/filen-sync.nix) keeps
    # dangling: on xps the daemon authenticates from its keyring
    # session and this copy is backup-only.
    "filen-backup-auth" = {
      sopsFile = ../../../secrets/filen.yaml;
      key = "filen-auth-config";
      owner = config.users.users.cookiegigi.name;
      mode = "0400";
    };
  };

  # home-manager.extraSpecialArgs ({inherit inputs;}) is set once in
  # modules/home/default.nix, next to useGlobalPkgs/backupCommand.

  home-manager.users.cookiegigi = {
    imports = [
      inputs.nixvim.homeModules.nixvim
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
