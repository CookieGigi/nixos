{
  virtualisation.quadlet.containers.openfoodfacts-mcp = {
    unitConfig = {
      Description = "Open Food Facts MCP server";
      After = ["network-online.target" "caddy-network.service"];
      Requires = ["caddy-network.service"];
    };
    containerConfig = {
      image = "ghcr.io/cyanheads/openfoodfacts-mcp-server:0.3.6@sha256:224bc1b83afe00d5070d5921de643f22370421acdf7950f04a25d4460ca79eb1";
      name = "openfoodfacts-mcp";
      networks = ["caddy.network"];
      dropCapabilities = ["all"];
      noNewPrivileges = true;
      healthCmd = ''bun -e "fetch('http://127.0.0.1:3010/healthz').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"'';
      notify = "healthy";
    };
    serviceConfig.RestartSec = 5;
  };
}
