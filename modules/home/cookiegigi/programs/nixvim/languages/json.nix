{pkgs, ...}: {
  lsp.servers.jsonls = {
    enable = true;
    package = pkgs.vscode-langservers-extracted;
    config = {
      cmd = ["vscode-json-language-server" "--stdio"];
      filetypes = ["json" "jsonc"];
      root_markers = [".git"];
      # The server-side formatter only serves the lsp_format fallback path;
      # conform's prettier entry below wins first.
      init_options.provideFormatter = true;
      # Without an association the server only checks JSON syntax. The two
      # schemas below cover the JSON files most likely to be edited outside a
      # project that registers its own schemas (e.g. deno/vscode do).
      settings.json.schemas = {
        "https://json.schemastore.org/package.json" = "package.json";
        "https://json.schemastore.org/tsconfig.json" = "tsconfig.json";
      };
    };
  };

  plugins = {
    conform-nvim.settings.formatters_by_ft = {
      json = ["prettier"];
      jsonc = ["prettier"];
    };

    # No lintersByFt entry: jsonls already reports JSON syntax errors as
    # diagnostics.
  };
}
