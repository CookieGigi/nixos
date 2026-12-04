{
  config,
  pkgs,
  ...
}: {
  # Backup tooling (docs/TODO.md → backup):
  # - age: ad-hoc encryption (sops-nix age key lives at
  #   /persist/var/lib/sops-nix/key.txt)
  # - filen-cli: official Filen cloud CLI (credentials persist in
  #   ~/.config/filen-cli — see persistence.nix)
  home.packages = with pkgs; [
    age
    filen-cli
  ];

  # Two-way sync of the Filen drive into ~/Sync (runbook: docs/filen.md).
  # The CLI only ever *reads* this registry (verified against filen-cli
  # 0.0.36 source), so a store symlink is safe; daemon state (session,
  # sync DB, ignorer cache) lives beside it under ~/.config/filen-cli,
  # which persistence.nix keeps. `ignore` patterns are gitignore-style,
  # relative to the pair root; the daemon materializes them into
  # ~/Sync/.filenignore on every start — never edit that file by hand.
  xdg.configFile."filen-cli/syncPairs.json".text = builtins.toJSON [
    {
      local = "${config.home.homeDirectory}/Sync";
      remote = "/";
      syncMode = "twoWay";
      alias = "sync";
      # Keeps dotfiles local-only: Filen's /.filen metadata folder and
      # the daemon-written .filenignore never round-trip through the sync.
      excludeDotFiles = true;
      # 90_BACKUPS (13G: server instances, LUKS header, config snapshots)
      # is the machine/server tier — it must not mirror onto the laptop.
      ignore = ["90_BACKUPS/"];
    }
  ];

  systemd.user.services.filen-sync = {
    Unit = {
      Description = "Filen two-way sync (~/Sync <-> Filen drive)";
      Documentation = "https://docs.filen.io/docs/cli/syncing";
    };
    Service = {
      # --quiet hides the per-cycle "Done syncing" chatter (errors still
      # reach the journal via stderr). The SDK retries transient network
      # failures itself; the restart covers what escapes it, e.g. boots
      # before the network is up.
      ExecStart = "${pkgs.filen-cli}/bin/filen --quiet sync --continuous";
      Restart = "on-failure";
      RestartSec = "10s";
      # The first population downloads ~95G; keep it in the background.
      Nice = 10;
      IOSchedulingClass = "best-effort";
      IOSchedulingPriority = 7;
    };
    Install.WantedBy = ["default.target"];
  };
}
