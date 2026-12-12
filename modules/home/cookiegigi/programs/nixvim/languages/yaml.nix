{pkgs, ...}: {
  lsp.servers.yamlls = {
    enable = true;
    package = pkgs.yaml-language-server;
    config = {
      cmd = ["yaml-language-server" "--stdio"];
      # The suffixed filetypes are Neovim's, used for compose/gitlab/helm
      # files; yamlls handles them all.
      filetypes = [
        "yaml"
        "yaml.docker-compose"
        "yaml.gitlab"
        "yaml.helm-values"
      ];
      root_markers = [".git"];
      settings = {
        # https://github.com/redhat-developer/vscode-redhat-telemetry#how-to-disable-telemetry-reporting
        redhat.telemetry.enabled = false;
        yaml = {
          # lspconfig turns the server-side formatter on too; conform's
          # prettier entry runs first, this only backs the lsp_format fallback.
          format.enable = true;
          schemas = {
            # compose files for podman/docker (see languages/docker.nix for
            # the Dockerfile side) and GitHub Actions workflows -- the two
            # schema-validated yamls most likely to be written on this flake's
            # hosts. A project with its own modeline/schema wins per file.
            "https://json.schemastore.org/docker-compose.json" = [
              "compose.yaml"
              "compose.yml"
              "docker-compose.yaml"
              "docker-compose.yml"
            ];
            "https://json.schemastore.org/github-workflow.json" = "/.github/workflows/*";
          };
        };
      };
    };
  };

  plugins = {
    conform-nvim.settings.formatters_by_ft = {
      yaml = ["prettier"];
      "yaml.docker-compose" = ["prettier"];
      "yaml.gitlab" = ["prettier"];
      "yaml.helm-values" = ["prettier"];
    };

    # yamllint runs with its stock `default` ruleset when a project has no
    # .yamllint (80-col lines, required leading `---`, ...), which is the same
    # behaviour as running the CLI by hand.
    lint.lintersByFt.yaml = ["yamllint"];
  };
}
