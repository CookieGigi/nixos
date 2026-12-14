{pkgs, ...}: let
  # Vendored from the published npm tarball so the MCP server runs offline
  # (no `npx -y` fetch at session start, no nodejs on the user PATH).
  duckduckgo-mcp = pkgs.callPackage ./duckduckgo-mcp-server {};
in {
  inherit duckduckgo-mcp;

  config = {
    model = "opencode-go/kimi-k2.6";
    small_model = "opencode-go/deepseek-v4-flash";
    default_agent = "build";

    tools = {
      lsp = true;
    };

    formatter = {
      nix = {
        command = ["nix" "fmt" "."];
        extensions = [".nix"];
      };
    };

    lsp = {
      nix = {
        command = ["${pkgs.nil}/bin/nil"];
        extensions = [".nix"];
      };
    };

    mcp = {
      duckduckgo = {
        type = "local";
        command = ["${duckduckgo-mcp}/bin/duckduckgo-mcp-server"];
        enabled = true;
      };
      context7 = {
        type = "remote";
        url = "https://mcp.context7.com/mcp";
        enabled = true;
      };
    };

    skills = {
      paths = ["/home/cookiegigi/.config/opencode/skills"];
    };

    plugin = [
      "@tarquinen/opencode-dcp@3.2.2"
      "cc-safety-net@2.9.6"
    ];

    username = "cookiegigi";

    autoupdate = false;
  };
}
