{pkgs, ...}: {
  programs.niri.enable = true;

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
  ];

  # Teal cursor for the greetd greeter (loaded by niri-greeter.kdl's
  # `cursor` block): the greeter user only sees the system profile,
  # same reason the nerd font lives in fonts.packages. The user
  # session gets its copy from HM (catppuccin.nix
  # gtk.cursorTheme.package). NB: bare pkgs.catppuccin-cursors
  # installs nothing (outputsToInstall = []); variants are outputs.
  environment.systemPackages = [
    pkgs.catppuccin-cursors.macchiatoTeal
  ];
}
