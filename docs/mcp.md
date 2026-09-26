# Server MCP services

Open Food Facts runs as a read-only Streamable HTTP MCP server on the private
`caddy.network` Podman bridge. Its endpoint is
`http://openfoodfacts-mcp:3010/mcp` inside that network; no host port, Caddy
route, or Cloudflare Tunnel route is exposed. The server uses the versioned
`cyanheads/openfoodfacts-mcp-server` image and calls the public Open Food Facts
API without credentials. Product data is community-contributed and must be
attributed to Open Food Facts when reused (ODbL).

Hermes discovers the endpoint from `mcp_servers.openfoodfacts` in its managed
`/persist/hermes/config.yaml` at gateway startup. The seed script updates this
entry on every start while preserving other Hermes settings. Open WebUI gets
the same endpoint through `TOOL_SERVER_CONNECTIONS` with Streamable HTTP type;
its `ENABLE_PERSISTENT_CONFIG=False` means admin UI edits to that list are
lost on restart. Manage additional Open WebUI MCP entries in the declared
JSON array instead. Enable the Open Food Facts tools for a chat under
Integrations; tool availability also depends on the selected model's tool
calling capability.

After deployment, check `podman healthcheck run openfoodfacts-mcp`,
`podman exec hermes hermes mcp list`, and the Open WebUI admin Integrations
page (External Tool Servers). Try a barcode lookup from both clients. The
endpoint is not authenticated, so keep it internal; other containers on
`caddy.network` can reach it.

Upstream: https://github.com/cyanheads/openfoodfacts-mcp-server
Open WebUI MCP guide: https://docs.openwebui.com/features/extensibility/mcp/
