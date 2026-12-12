{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  # Headless host: no Secret Service runs to hold the CLI's credentials
  # crypto key, so the daemon authenticates from the sops-deployed auth
  # config instead (modules/server/sops.nix → /run/secrets, tmpfs;
  # symlinked into the data dir by ExecStartPre below). Verified against
  # filen-cli 0.0.36: the auth-config branch of the auth chain runs
  # before the keyring one, and follows symlinks.
  isHeadless = (osConfig.networking.hostName or "") == "server";
in {
  # Filen two-way sync of the cloud drive into ~/Sync (runbook:
  # docs/filen.md). Imported by BOTH homes (xps + server) so each
  # machine keeps its own local mirror of the same drive — the same
  # multi-device model as the Filen desktop app. Credentials persist in
  # ~/.config/filen-cli (persistence.nix / persistence-server.nix); the
  # first interactive `filen` login on a new machine writes them.
  home.packages = [pkgs.filen-cli];

  # The CLI only ever *reads* this registry (verified against filen-cli
  # 0.0.36 source), so a store symlink is safe; daemon state (session,
  # sync DB, ignorer cache) lives beside it under ~/.config/filen-cli,
  # which the persistence modules keep. `ignore` patterns are
  # gitignore-style, relative to the pair root; the daemon materializes
  # them into ~/Sync/.filenignore on every start — never edit that file
  # by hand.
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
      # is the machine/server tier — it must not mirror onto the clients.
      ignore = ["90_BACKUPS/"];
    }
  ];

  systemd.user.services.filen-sync = {
    Unit = {
      Description = "Filen two-way sync (~/Sync <-> Filen drive)";
      Documentation = "https://docs.filen.io/docs/cli/syncing";
    };
    Service = {
      # Headless auth (see isHeadless above): point the CLI's auth-config
      # slot at the sops tmpfs copy before every start — idempotent, and
      # it recreates the link if the persistence bind is fresh. A
      # dangling link (secret not deployed yet, early boot) fails
      # existsSync and falls through the auth chain, so the unit just
      # retries on its next restart.
      ExecStartPre = lib.mkIf isHeadless [
        "${pkgs.coreutils}/bin/mkdir -p %h/.config/filen-cli"
        "${pkgs.coreutils}/bin/ln -sfn /run/secrets/filen-auth-config %h/.config/filen-cli/.filen-cli-auth-config"
      ];
      # --quiet hides the per-cycle "Done syncing" chatter (errors still
      # reach the journal via stderr). The SDK retries transient network
      # failures itself; the restart covers what escapes it, e.g. boots
      # before the network is up or before the one-time `filen` login
      # has saved credentials (the unit retries every 10s until then).
      ExecStart = "${pkgs.filen-cli}/bin/filen --quiet sync --continuous";
      Restart = "on-failure";
      RestartSec = "10s";
      # The first population downloads ~95G (per machine); keep it in
      # the background.
      Nice = 10;
      IOSchedulingClass = "best-effort";
      IOSchedulingPriority = 7;
    };
    Install.WantedBy = ["default.target"];
  };
}
