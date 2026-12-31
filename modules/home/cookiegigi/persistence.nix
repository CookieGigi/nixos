_: {
  home.persistence."/persist" = {
    directories = [
      # 0700 on the sensitive entries (TODO security review: home/
      # persistence confidentiality) — impermanence applies mode only at
      # creation, existing dirs were corrected once on the live system.
      {
        directory = ".ssh";
        mode = "0700";
      }
      # GitHub CLI authentication and configuration
      {
        directory = ".config/gh";
        mode = "0700";
      }
      "Downloads"
      # Filen two-way sync mirror (live data, ~95G; see programs/filen-sync.nix)
      {
        directory = "Sync";
        mode = "0700";
      }
      "nixos"
      "Projects"
      ".cache/uad/backups/"
      # GNOME Keyring (secret service) persistence for proton-pass-cli
      {
        directory = ".local/share/keyrings";
        mode = "0700";
      }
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
      {
        directory = ".cache/opencode";
        mode = "0700";
      }
      ".cache/pnpm"
      # uv Python toolchains and state
      ".local/share/uv"
      # Stardew Valley (saves, SMAPI logs/config)
      ".config/StardewValley"
      # Filen CLI credentials, session + sync DB (programs/filen-sync.nix)
      {
        directory = ".config/filen-cli";
        mode = "0700";
      }
      # mbsync staging Maildir for the weekly mail backup (programs/backup.nix)
      {
        directory = ".local/share/mail-backup";
        mode = "0700";
      }
      # Backup monitoring state: <job>.json status files, events.log,
      # freshness nag state (programs/backup.nix → backup-state helper).
      # Without this every reboot looks like "never backed up".
      {
        directory = ".local/state/backup-monitor";
        mode = "0700";
      }
      # OpenCode transcripts + logs can contain secrets (declared here, not
      # in programs/opencode/default.nix, which the server also imports;
      # the server keeps its own plain declaration in server-config.nix).
      {
        directory = ".local/share/opencode";
        mode = "0700";
      }
      {
        directory = ".local/state/opencode";
        mode = "0700";
      }
      # systemd user timer stamps (stamp-*.timer, mtime = last trigger):
      # the memory Persistent= reads to catch up missed slots at boot.
      # On tmpfs every reboot looked like a never-run timer, so a Sunday
      # slot missed while the laptop is powered off was skipped, not
      # caught up on the next boot (backup timers: programs/backup.nix).
      ".local/share/systemd/timers"
    ];
  };
}
