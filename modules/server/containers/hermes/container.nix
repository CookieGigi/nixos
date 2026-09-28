{pkgs, ...}: let
  initialConfig = (pkgs.formats.yaml {}).generate "hermes-config.yaml" {
    model = {
      provider = "custom";
      default = "Ornith-1.5-9B-Q5_K_M";
      base_url = "http://llama:8080/v1";
      api_key = "none";
      api_mode = "chat_completions";
    };

    terminal.backend = "local";

    dashboard.public_url = "https://hermes.cookiegigi.com";
  };

  seedConfig = pkgs.writeShellScript "hermes-seed-config" ''
    set -euo pipefail

    if [ ! -e /persist/hermes/config.yaml ]; then
      ${pkgs.coreutils}/bin/install -m 0600 \
        ${initialConfig} /persist/hermes/config.yaml
    fi
    ${pkgs.python3.withPackages (ps: [ps.pyyaml])}/bin/python \
      ${./seed-config.py} /persist/hermes/config.yaml
  '';
  workflow = pkgs.writeText "hermes-comfyui-workflow.json" (builtins.toJSON (import ../open-webui/comfyui-workflow.nix));
in {
  virtualisation.quadlet.containers.hermes = {
    unitConfig = {
      Description = "Hermes Agent";
      After = ["network-online.target" "caddy-network.service" "podman-llama.service" "searxng.service" "openfoodfacts-mcp.service"];
      Requires = ["caddy-network.service" "podman-llama.service"];
      Wants = ["searxng.service" "openfoodfacts-mcp.service"];
      RequiresMountsFor = "/persist/hermes";
    };
    containerConfig = {
      image = "docker.io/nousresearch/hermes-agent:latest";
      name = "hermes";
      networks = ["caddy.network" "signal-cli.network"];
      volumes = [
        "/persist/hermes:/opt/data"
        "${./image-gen}:/opt/data/plugins/image_gen/comfyui-local:ro"
        "${workflow}:/opt/data/comfyui-workflow.json:ro"
      ];
      environments = {
        HERMES_UID = "409";
        HERMES_GID = "409";
        HERMES_DASHBOARD = "1";
        HERMES_GATEWAY_BOOTSTRAP_STATE = "running";
        TZ = "Europe/Paris";
        SEARXNG_URL = "http://searxng:8080";
        COMFYUI_URL = "http://192.168.1.14:8188";
      };
      environmentFiles = ["/run/secrets/hermes-dashboard-env"];
      exec = "gateway run";
    };
    serviceConfig = {
      # Container-writable config must never be processed with host root privileges.
      ExecStartPre = "${pkgs.util-linux}/bin/setpriv --reuid=409 --regid=409 --clear-groups --no-new-privs ${seedConfig}";
      UMask = "0077";
      RestartSec = 5;
    };
  };
}
