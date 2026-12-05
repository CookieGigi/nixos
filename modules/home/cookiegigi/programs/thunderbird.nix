{
  pkgs,
  config,
  ...
}: let
  # Shared background (modules/home/cookiegigi/theme.nix). The theme's
  # macchiato base/crust surfaces are retinted to it, mirroring the Kvantum
  # substitution in catppuccin.nix.
  background = config.cookiegigi.theme.backgroundColor;

  # Catppuccin Macchiato (teal accent) static theme, pinned to a
  # catppuccin/thunderbird commit. Themes live in the repo's themes/
  # directory; no GitHub releases are published.
  themeXpi = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/catppuccin/thunderbird/575ab278460137dba10c1a23d00af0bc583fe509/themes/macchiato/macchiato-teal.xpi";
    sha256 = "sha256-ipuKM+Y+70TVEZvgWGftAtlej11qGV5XFgOjqczTuPI=";
  };
  # applications.gecko.id from the XPI manifest. The derivation asserts the
  # pinned XPI still carries this ID because extensions.activeThemeID
  # below must reference the same one.
  themeId = "{d3f3abb5-21aa-57fd-80e3-a9a1887b1d16}";

  catppuccinTheme =
    pkgs.runCommand "catppuccin-macchiato-teal-thunderbird" {
      nativeBuildInputs = with pkgs; [
        jq
        unzip
        zip
      ];
    } ''
      extId=$(unzip -qc ${themeXpi} manifest.json | jq -r .applications.gecko.id)
      if [ "$extId" != "${themeId}" ]; then
        echo "theme id drifted: expected ${themeId}, got $extId" >&2
        exit 1
      fi
      mkdir theme
      unzip -q ${themeXpi} -d theme
      substituteInPlace theme/manifest.json \
        --replace-fail "#24273a" "${background}" \
        --replace-fail "#181926" "${background}"
      outDir="$out/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}"
      mkdir -p "$outDir"
      (cd theme && zip -q -X -r "$outDir/${themeId}.xpi" .)
    '';
in {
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
      extensions = [catppuccinTheme];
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
        # Catppuccin theme wiring: home-manager side-loads the XPI from
        # profiles.<name>.extensions into the profile's extensions/
        # directory. Thunderbird registers side-loaded themes as
        # userDisabled and no pref activates a disabled theme, so the
        # theme was enabled once by flipping extensions.json (active:
        # true) while Thunderbird was stopped; the pinned activeThemeID
        # keeps that choice declared across restarts. If the profile is
        # ever recreated, re-enable the theme once under Settings >
        # Add-ons. experiments.enabled unlocks the theme_experiment
        # mappings (folder tree, message list and calendar surfaces).
        "extensions.autoDisableScopes" = 0;
        "extensions.experiments.enabled" = true;
        "extensions.activeThemeID" = themeId;
      };
    };
  };

  home.persistence."/persist" = {
    directories = [
      ".thunderbird"
    ];
  };
}
