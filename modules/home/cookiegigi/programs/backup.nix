{pkgs, ...}: {
  # Backup tooling (docs/TODO.md → backup):
  # - age: ad-hoc encryption (sops-nix age key lives at
  #   /persist/var/lib/sops-nix/key.txt)
  # - filen-cli: official Filen cloud CLI (credentials persist in
  #   ~/.config/filen-cli — see persistence.nix)
  home.packages = with pkgs; [
    age
    filen-cli
  ];
}
