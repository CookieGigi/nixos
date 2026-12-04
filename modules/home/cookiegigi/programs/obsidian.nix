{
  programs.obsidian = {
    enable = true;

    # The real vault (moved from ~/Documents/Couple/Couple when the
    # pre-organization copies were retired into ~/Sync — docs/filen.md).
    # Dotfiles never sync, so the vault's .obsidian config stays
    # device-local while the notes round-trip through Filen.
    # defaultSettings is deliberately unset: HM would swap the vault's
    # own .obsidian/app.json for a read-only store symlink.
    vaults.couple.target = "Sync/84_NOTES/Couple";
  };
}
