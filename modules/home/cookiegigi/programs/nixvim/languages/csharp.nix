{
  lib,
  pkgs,
  ...
}: {
  lsp.servers.omnisharp = {
    enable = true;
    package = pkgs.omnisharp-roslyn;
    config = {
      # Mirrors nvim-lspconfig minus `--hostPID <nvim pid>`: that argument only
      # helps OmniSharp reap itself if the editor dies without cleanup, and a
      # runtime pid cannot be spelled as a static string list. nvim already
      # stops its LSP clients on exit.
      cmd = [
        "OmniSharp"
        "-z"
        "DotNet:enablePackageRestore=false"
        "--encoding"
        "utf-8"
        "--languageserver"
      ];
      filetypes = ["cs" "vb"];
      # root_markers cannot carry the "*.sln"/"*.csproj" globs lspconfig uses:
      # `vim.fs.find` stat()s literal names only when walking upwards. The
      # root chain is therefore a function, keeping lspconfig's priority
      # order: *.slnx, *.sln, *.csproj, omnisharp.json, then .git.
      root_dir = lib.nixvim.mkRaw ''
        function(bufnr, on_dir)
          local fname = vim.api.nvim_buf_get_name(bufnr)
          local match = vim.fs.find(function(name)
            return name:match("%.slnx?$") ~= nil
              or name:match("%.csproj$") ~= nil
              or name == "omnisharp.json"
          end, { upward = true, path = vim.fs.dirname(fname), limit = 1 })[1]
          on_dir(match and vim.fs.dirname(match) or vim.fs.root(fname, { ".git" }))
        end
      '';
      # Read .editorconfig style rules for document formatting requests, same
      # as lspconfig's default settings; the other defaults are opt-in and
      # stay off.
      settings.FormattingOptions.EnableEditorConfigSupport = true;
    };
  };

  plugins = {
    # The opinionated C# formatter; autoInstall resolves the name to
    # pkgs.csharpier. Projects that pin their own csharpier win through PATH
    # order (a devshell prefix shadows the wrapper's copy).
    conform-nvim.settings.formatters_by_ft.cs = ["csharpier"];

    # No lintersByFt entry: nvim-lint ships no C# linter, and the Roslyn
    # compiler/analyzer diagnostics come from OmniSharp itself. neotest has
    # a dotnet adapter, but it needs an imperative .NET global tool
    # (NeovimDotnetTestExplorer) which has no place in this flake, so it is
    # left out.
  };
}
