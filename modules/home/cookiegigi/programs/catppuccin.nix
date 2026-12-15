{
  pkgs,
  config,
  ...
}: let
  background = config.cookiegigi.theme.backgroundColor;
  catppuccinKvantum = pkgs.catppuccin-kvantum.override {
    variant = "macchiato";
    accent = "teal";
  };
  customKvantum = pkgs.runCommand "catppuccin-macchiato-teal-custom" {} ''
    themeDir="$out/share/Kvantum/catppuccin-macchiato-teal-custom"
    mkdir -p "$themeDir"
    cp -a ${catppuccinKvantum}/share/Kvantum/catppuccin-macchiato-teal/. "$themeDir/"
    chmod -R u+w "$themeDir"
    mv "$themeDir/catppuccin-macchiato-teal.kvconfig" "$themeDir/catppuccin-macchiato-teal-custom.kvconfig"
    mv "$themeDir/catppuccin-macchiato-teal.svg" "$themeDir/catppuccin-macchiato-teal-custom.svg"
    substituteInPlace "$themeDir/catppuccin-macchiato-teal-custom.kvconfig" \
      --replace-fail "window.color=#24273A" "window.color=${background}" \
      --replace-fail "base.color=#1E2030" "base.color=${background}"
  '';
  # ── Catppuccin Macchiato Teal palette with configured base ────
  c = {
    base = background;
    mantle = "#1e2030";
    crust = "#181926";
    surface0 = "#363a4f";
    surface1 = "#494d64";
    surface2 = "#5b6078";
    overlay0 = "#6e738d";
    overlay1 = "#8087a2";
    overlay2 = "#939ab7";
    subtext0 = "#a5adcb";
    subtext1 = "#b8c0e0";
    text = "#cad3f5";
    lavender = "#b7bdf8";
    blue = "#8aadf4";
    sapphire = "#7dc4e4";
    sky = "#91d7e3";
    teal = "#8bd5ca";
    green = "#a6da95";
    yellow = "#eed49f";
    peach = "#f5a97f";
    maroon = "#ee99a0";
    red = "#ed8796";
    mauve = "#c6a0f6";
    pink = "#f5bde6";
    flamingo = "#f0c6c6";
    rosewater = "#f4dbd6";
  };
in {
  # ── GTK ────────────────────────────────────────────────────────
  gtk = {
    enable = true;
    # The overridden package ships its themes as
    # catppuccin-macchiato-teal-standard{,-hdpi,-xhdpi} (lowercase,
    # size-suffixed; verified in the live store path). The old name
    # matched nothing: GTK3/4 apps silently fell back to Adwaita and
    # xdg-desktop-portal-gnome logged a gtk.css parse error every boot.
    # Scale 1.0 → the "standard" (unscaled) variant.
    theme = {
      name = "catppuccin-macchiato-teal-standard";
      package = pkgs.catppuccin-gtk.override {
        variant = "macchiato";
        accents = ["teal"];
      };
    };
    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.catppuccin-papirus-folders.override {
        flavor = "macchiato";
        accent = "teal";
      };
    };
    # catppuccin-cursors has no variant/accent override in this pin: it
    # is one monolithic build exposing every variant as a separate
    # output (frappeBlue .. macchiatoTeal) with outputsToInstall = [],
    # so the bare package installs ZERO files — which is why no cursor
    # dir ever existed on disk despite this entry. The macchiatoTeal
    # output ships share/icons/catppuccin-macchiato-teal-cursors,
    # exactly the name below.
    cursorTheme = {
      name = "catppuccin-macchiato-teal-cursors";
      package = pkgs.catppuccin-cursors.macchiatoTeal;
      size = 24;
    };
    gtk3 = {
      extraConfig = {
        Settings = ''
          gtk-application-prefer-dark-theme=1
        '';
      };
      extraCss = ''
        window,
        .background {
          background-color: ${background};
        }
      '';
    };
    gtk4 = {
      extraConfig = {
        Settings = ''
          gtk-application-prefer-dark-theme=1
        '';
      };
      extraCss = ''
        window.background {
          background-color: ${background};
        }
      '';
      theme = config.gtk.theme;
    };
  };

  # ── Qt / Kvantum ─────────────────────────────────────────────
  qt = {
    enable = true;
    platformTheme.name = "kvantum";
    style.name = "kvantum";
  };
  xdg.configFile."Kvantum/kvantum.kvconfig".text = "theme=catppuccin-macchiato-teal-custom\n";

  # ── Mako (notifications) ─────────────────────────────────────
  services.mako.settings = {
    background-color = "${c.base}ee";
    text-color = "${c.text}ff";
    border-color = "${c.teal}ff";
    border-size = 2;
    border-radius = 12;
    padding = "12,16";
    margin = "10,10,10,10";
    font = "JetBrains Mono 10";
    default-timeout = 5000;
    group-by = "summary";
    max-history = 100;
    "mode=do-not-disturb" = {
      invisible = 1;
    };
    # Critical toasts carry actionable alerts (backup failing, journal
    # errors): they outlive the 5 s default at 30 s — deliberately NOT
    # persist-to-dismiss (0): the notification center keeps expired
    # toasts as history, so a stack of undismissable toasts would only
    # cost attention. Styling mirrors the center's critical-card
    # convention (NotificationCenter.qml: mantle card, peach border).
    # Rendered as a mako criteria section ([urgency=critical]); only
    # style options + timeout are overridden, everything else inherits.
    "urgency=critical" = {
      background-color = "${c.mantle}ee";
      border-color = "${c.peach}ff";
      default-timeout = 30000;
    };
  };

  # ── Home: packages, cursor env, persistence ────────────────────
  home = {
    packages = [customKvantum];

    # gtk-3.0/4.0 only: GTK writes file-chooser `bookmarks` here at
    # runtime alongside the HM-managed settings.ini. mako's config dir
    # is pure HM output (one store symlink) — activation rebuilds it.
    persistence."/persist" = {
      directories = [
        ".config/gtk-3.0"
        ".config/gtk-4.0"
      ];
    };
  };

  # ── Cursor session env (user-manager) ─────────────────────────
  # XCURSOR_* for processes that don't inherit niri's own cursor
  # config: niri reads its config.kdl `cursor` block and injects
  # XCURSOR_THEME/XCURSOR_SIZE into everything it spawns (foot, qs,
  # apps), but systemd user units (e.g. a restarted
  # quickshell-bar.service) and the apps they launch only see the
  # user-manager env — this is HM's purpose-built option for that
  # path (writes environment.d/10-home-manager.conf,
  # environment.d(5); the QT/LOCALE vars ride the same file.
  # home.sessionVariables would only feed the shell profile —
  # verified against the generated file, which carries no
  # home.sessionVariables). Same values as the kdl block and
  # gtk.cursorTheme above.
  systemd.user.sessionVariables = {
    XCURSOR_THEME = "catppuccin-macchiato-teal-cursors";
    XCURSOR_SIZE = "24";
  };
}
