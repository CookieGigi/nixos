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
