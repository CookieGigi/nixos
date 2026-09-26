{
  environment.etc."containers/systemd/openfoodfacts-mcp.container".text = ''
    [Unit]
    Description=Open Food Facts MCP server
    After=network-online.target caddy-network.service
    Requires=caddy-network.service

    [Container]
    Image=ghcr.io/cyanheads/openfoodfacts-mcp-server:0.3.6@sha256:224bc1b83afe00d5070d5921de643f22370421acdf7950f04a25d4460ca79eb1
    ContainerName=openfoodfacts-mcp
    Network=caddy.network
    DropCapability=all
    NoNewPrivileges=true
    HealthCmd=bun -e "fetch('http://127.0.0.1:3010/healthz').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"
    Notify=healthy

    [Service]
    Restart=always
    RestartSec=5

    [Install]
    WantedBy=multi-user.target
  '';
}
