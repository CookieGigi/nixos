{pkgs, ...}: {
  # Marksman understands wiki-links and headings rather than prose, so it
  # complements the treesitter highlighting without bringing a heavy prose
  # checker in.
  lsp.servers.marksman = {
    enable = true;
    package = pkgs.marksman;
    config = {
      cmd = ["marksman" "server"];
      filetypes = ["markdown" "markdown.mdx"];
      root_markers = [".marksman.toml" ".git"];
    };
  };

  plugins = {
    conform-nvim.settings.formatters_by_ft.markdown = ["prettier"];

    # markdownlint (v1 CLI, not cli2 -- nvim-lint has both) reports style
    # issues as warnings only, and projects tune the ruleset with their own
    # .markdownlint file.
    lint.lintersByFt.markdown = ["markdownlint"];
  };
}
