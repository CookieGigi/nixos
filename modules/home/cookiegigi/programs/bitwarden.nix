{pkgs, ...}: {
  # Bitwarden CLI (`bw`): scriptable vault client used by the backup
  # workflow (docs/TODO.md: secrets → Bitwarden secure notes). Desktop
  # only — the server has no use for it and it drags a Node closure.
  home.packages = with pkgs; [
    bitwarden-cli
  ];

  # ── Persistence ────────────────────────────────────────────────
  home.persistence."/persist" = {
    directories = [
      # Vault cache + access tokens (data.json). bw creates the dir 0700
      # itself, but impermanence would stage the /persist copy 0755.
      {
        directory = ".config/Bitwarden CLI";
        mode = "0700";
      }
    ];
  };
}
