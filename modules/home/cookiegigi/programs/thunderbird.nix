{pkgs, ...}: {
  # On-demand IMAP UNSEEN counter backing the Mail row in the notification
  # center (quickshell/services/MailStatus.qml runs it when a center is
  # open). Credentials are read from pass at runtime; nothing sensitive
  # enters the store.
  home.packages = [
    (pkgs.writeShellScriptBin "mail-unread" ''
      exec ${pkgs.python3}/bin/python3 ${./mail-unread.py} "$@"
    '')
  ];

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
        # The notification center's mako toast is the only new-mail signal
        # wanted; the audible biff (default on) stays off.
        "mail.biff.play_sound" = false;
      };
    };
  };

  home.persistence."/persist" = {
    directories = [
      ".thunderbird"
    ];
  };
}
