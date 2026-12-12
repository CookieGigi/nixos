{pkgs, ...}: {
  # nvim-lspconfig resolves the root through `cargo metadata` (workspace root,
  # falling back to the crate dir). The plain markers below approximate that
  # with the nearest Cargo.toml, which is close enough: root_dir only picks
  # the workspace folder, rust-analyzer re-derives the true workspace itself.
  lsp.servers.rust_analyzer = {
    enable = true;
    package = pkgs.rust-analyzer;
    config = {
      cmd = ["rust-analyzer"];
      filetypes = ["rust"];
      root_markers = [
        "Cargo.toml"
        "rust-project.json"
        ".git"
      ];
    };
  };

  plugins = {
    # rust-analyzer formats through rustfmt, but listing it in conform keeps
    # `<leader>cf`/format-on-save working without an attached LSP session too
    # (e.g. a stray .rs file outside any cargo project). autoInstall
    # (plugins/formatter.nix) puts nixpkgs' rustfmt on the nvim wrapper's PATH,
    # where rust-analyzer finds it the same way.
    conform-nvim.settings.formatters_by_ft.rust = ["rustfmt"];

    # No lintersByFt entry: rust-analyzer runs cargo check itself on save and
    # publishes those diagnostics, so an nvim-lint pass would duplicate them.

    # neotest itself is configured in plugins/neotest.nix; only the adapter
    # is language specific. neotest-rust discovers tests via treesitter and
    # shells out to `cargo`/`cargo nextest` from the project's own toolchain,
    # so it needs no path wiring here.
    neotest.adapters.rust = {
      enable = true;
      package = pkgs.vimPlugins.neotest-rust;
    };
  };
}
