{
  imports = [
    ./git.nix
    ./nixvim.nix
    ./zsh.nix
    ./lazygit.nix
    ./nix-direnv.nix
    ./yazi
    ./devtools.nix
    ./proton.nix
    ./unzip.nix
    ./opencode/server-config.nix
    # Filen two-way sync into ~/Sync — the server keeps its own mirror
    # of the drive (runbook: docs/filen.md; one-time `filen` login).
    ./filen-sync.nix
  ];
}
