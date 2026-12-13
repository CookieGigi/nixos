{
  virtualisation.quadlet.containers.docling = {
    unitConfig = {
      Description = "Docling document extraction service";
      After = ["network-online.target" "caddy-network.service"];
      Requires = ["caddy-network.service"];
    };
    containerConfig = {
      image = "ghcr.io/docling-project/docling-serve-cpu:v1.42.0";
      name = "docling";
      networks = ["caddy.network"];
      user = "1001";
      group = "0";
      environments.DOCLING_SERVE_ENABLE_UI = "true";
      dropCapabilities = ["all"];
      noNewPrivileges = true;
    };
    serviceConfig.RestartSec = 5;
  };
}
