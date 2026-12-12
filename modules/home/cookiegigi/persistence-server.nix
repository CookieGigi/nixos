_: {
  home.persistence."/persist" = {
    directories = [
      ".ssh"
      "nixos"
      "projects"
      ".opencode"
      ".config/opencode"
      # Filen two-way sync mirror (live data, ~95G; programs/filen-sync.nix)
      "Sync"
      # Filen CLI credentials, session + sync DB (programs/filen-sync.nix)
      ".config/filen-cli"
      # GNOME Keyring (secret service) persistence for proton-pass-cli
      ".local/share/keyrings"
      # Neovim state
      ".local/share/nvim"
      ".local/state/nvim"
      ".cache/nvim"
    ];
  };
}
