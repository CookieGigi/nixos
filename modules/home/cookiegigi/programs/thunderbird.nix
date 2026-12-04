_: {
  programs.thunderbird = {
    enable = true;

    policies = {
      DisableTelemetry = true;
      DisableFirefoxStudies = true;
      DontCheckDefaultBrowser = true;
      OverrideFirstRunPage = "";
      OverridePostUpdatePage = "";
    };

    profiles."cookiegigi" = {
      isDefault = true;
      settings = {
        # Respect the dark GTK/Wayland theme.
        "ui.systemUsesDarkTheme" = 1;
        "mailnews.wraplength" = 80;
        # Background mail engine for the notification center: niri spawns
        # Thunderbird at login onto the "mail" workspace (niri/config.kdl)
        # and new-mail alerts go through mako. Per-account auto-check
        # (mail.server.serverN.check_new_mail) is already enabled for both
        # IMAP accounts; it is deliberately not pinned here because server
        # numbering is internal to the profile and drifts when accounts
        # are re-added.
        "mail.biff.show_alert" = true;
      };
    };
  };

  home.persistence."/persist" = {
    directories = [
      ".thunderbird"
    ];
  };
}
