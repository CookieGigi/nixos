_: {
  home.persistence."/persist" = {
    directories = [
      ".ssh"
      # GitHub CLI authentication and configuration
      ".config/gh"
      "Downloads"
      # Filen two-way sync mirror (live data, ~95G; see programs/backup.nix)
      "Sync"
      "nixos"
      "Projects"
      ".cache/uad/backups/"
      # GNOME Keyring (secret service) persistence for proton-pass-cli
      ".local/share/keyrings"
      # Neovim state
      ".local/share/nvim"
      ".local/state/nvim"
      ".cache/nvim"
      # Steam
      ".local/share/Steam"
      ".steam"
      "Games/Steam"
      # dev caches that are expensive to rebuild (uv package archive,
      # opencode runtime-downloaded packages)
      ".cache/uv"
      ".cache/opencode"
      # uv Python toolchains and state
      ".local/share/uv"
      # GitHub Copilot CLI state
      ".copilot"
      # Stardew Valley (saves, SMAPI logs/config)
      ".config/StardewValley"
      # Filen CLI credentials + session (backup uploads)
      ".config/filen-cli"
      # mbsync staging Maildir for the weekly mail backup (programs/backup.nix)
      ".local/share/mail-backup"
      # Backup monitoring state: <job>.json status files, events.log,
      # freshness nag state (programs/backup.nix → backup-state helper).
      # Without this every reboot looks like "never backed up".
      ".local/state/backup-monitor"
    ];
  };
}
