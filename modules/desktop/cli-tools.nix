{pkgs, ...}: {
  # Laptop-side dev/inspection CLIs. Deliberately desktop-only (not in
  # modules/common): the server has no build workflow and no persisted gh
  # auth state, so it never uses these.
  environment.systemPackages = with pkgs; [
    dig
    gh
    gnumake
  ];
}
