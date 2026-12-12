{pkgs, ...}: {
  # Neovim detects podman's Containerfile as the `dockerfile` filetype too,
  # so one server covers both spellings. Compose files on the yaml side are
  # handled by yamlls (languages/yaml.nix).
  lsp.servers.dockerls = {
    enable = true;
    package = pkgs.dockerfile-language-server;
    config = {
      cmd = ["docker-langserver" "--stdio"];
      filetypes = ["dockerfile"];
      # The file itself is the marker when it carries the canonical name;
      # *.Dockerfile/Containerfile.prod style names fall back to the git root.
      root_markers = [
        "Dockerfile"
        "Containerfile"
        ".git"
      ];
    };
  };

  plugins = {
    conform-nvim.settings.formatters_by_ft.dockerfile = ["dockerfmt"];

    # hadolint checks both Dockerfile and Containerfile instructions --
    # it parses the SHELL syntax, not the filename.
    lint.lintersByFt.dockerfile = ["hadolint"];
  };
}
