{pkgs, ...}: {
  lsp.servers.taplo = {
    enable = true;
    package = pkgs.taplo;
    config = {
      cmd = ["taplo" "lsp" "stdio"];
      filetypes = ["toml"];
      root_markers = [
        ".taplo.toml"
        "taplo.toml"
        ".git"
      ];
    };
  };

  plugins = {
    # conform's "taplo" runs `taplo fmt` -- the same binary as the LSP above,
    # so autoInstall and the server package resolve to one store path.
    conform-nvim.settings.formatters_by_ft.toml = ["taplo"];

    # No lintersByFt entry: nvim-lint has no TOML linter, and taplo already
    # reports duplicate keys and schema violations as diagnostics.
  };
}
