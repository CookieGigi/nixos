{...}: {
  imports = [
    ./container.nix
    ./users.nix
  ];

  # The hf-token sops secret is declared once, centrally, in
  # modules/server/sops.nix (with the consumer notes).
}
