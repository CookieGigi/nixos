# Desktop-only yazi openers, imported from programs/default.nix (the
# server home never pulls this). `xdg.configFile.<name>.text` is
# `nullOr lines`, so these TOML sections concatenate onto the [mgr]
# block from ./default.nix. firefox and oculante are desktop
# packages (programs/firefox.nix, programs/oculante.nix); on the
# server these rules used to spawn nonexistent binaries.
{
  xdg.configFile."yazi/yazi.toml".text = ''
    [opener]
    oculante = [
      { run = "oculante %s", orphan = true, for = "unix" }
    ]
    firefox = [
      { run = "firefox %s", orphan = true, for = "unix" }
    ]

    [open]
    rules = [
      { mime = "image/*", use = "oculante" },
      { mime = "application/pdf", use = "firefox" },
      { mime = "text/html", use = "firefox" },
      { mime = "application/xhtml+xml", use = "firefox" },
      { mime = "image/svg+xml", use = "firefox" },
      { mime = "application/xml", use = "firefox" },
      { mime = "text/xml", use = "firefox" },
      { mime = "text/*", use = "firefox" },
      { mime = "application/json", use = "firefox" },
      { mime = "application/javascript", use = "firefox" },
    ]
  '';
}
