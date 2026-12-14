_: {
  home.persistence."/persist" = {
    directories = [
      ".ssh"
      # GitHub CLI authentication and configuration
      ".config/gh"
      "Downloads"
      # Filen two-way sync mirror (live data, ~95G; see programs/filen-sync.nix)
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
      # opencode runtime-downloaded packages, pnpm content store)
      ".cache/uv"
      ".cache/opencode"
      ".cache/pnpm"
      # uv Python toolchains and state
      ".local/share/uv"
      # Stardew Valley (saves, SMAPI logs/config)
      ".config/StardewValley"
      # Filen CLI credentials, session + sync DB (programs/filen-sync.nix)
      ".config/filen-cli"
      # mbsync staging Maildir for the weekly mail backup (programs/backup.nix)
      ".local/share/mail-backup"
      # Backup monitoring state: <job>.json status files, events.log,
      # freshness nag state (programs/backup.nix → backup-state helper).
      # Without this every reboot looks like "never backed up".
      ".local/state/backup-monitor"
      # systemd user timer stamps (stamp-*.timer, mtime = last trigger):
      # the memory Persistent= reads to catch up missed slots at boot.
      # On tmpfs every reboot looked like a never-run timer, so a Sunday
      # slot missed while the laptop is powered off was skipped, not
      # caught up on the next boot (backup timers: programs/backup.nix).
      ".local/share/systemd/timers"
    ];
  };
}
