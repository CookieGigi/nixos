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

  # System PAM service for the Quickshell lockscreen. Using /etc/pam.d
  # avoids probing for a missing `other` fallback in a custom PAM directory.
  security.pam.services.quickshell.text = ''
    auth sufficient pam_unix.so likeauth try_first_pass
    auth required pam_deny.so
  '';
}
