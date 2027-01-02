{
  config,
  pkgs,
  ...
}: let
  # Locally managed tunnel (2027-01-02 migration from the dashboard-managed
  # token tunnel): ingress routes are declared here and enforced by this
  # flake — the dashboard can no longer reroute them (cloudflare-tunnel.md).
  # The tunnel ID is public (it appears in the DNS CNAME targets).
  tunnelId = "a267ae2d-cd47-45e7-8e3a-89e300558f19";
  configYaml = pkgs.writeText "cloudflared-config.yml" ''
    tunnel: ${tunnelId}
    credentials-file: /run/credentials/cloudflared.service/tunnel-credentials
    ingress:
      - hostname: auth.cookiegigi.com
        service: https://127.0.0.1:8443
        originRequest:
          originServerName: auth.cookiegigi.com
      - hostname: photo.cookiegigi.com
        service: https://127.0.0.1:8443
        originRequest:
          originServerName: photo.cookiegigi.com
      - hostname: bookorbit.cookiegigi.com
        service: https://127.0.0.1:8443
        originRequest:
          originServerName: bookorbit.cookiegigi.com
      - service: http_status:404
  '';
in {
  sops.secrets."cloudflared-tunnel-credentials".restartUnits = ["cloudflared.service"];

  systemd.services.cloudflared = {
    description = "Cloudflare Tunnel (locally managed, declarative ingress)";
    wantedBy = ["multi-user.target"];
    wants = ["network-online.target"];
    after = ["network-online.target"];
    serviceConfig = {
      DynamicUser = true;
      LoadCredential = "tunnel-credentials:${config.sops.secrets."cloudflared-tunnel-credentials".path}";
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate --config ${configYaml} run";
      Restart = "on-failure";
      RestartSec = "5s";
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      AmbientCapabilities = "";
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      PrivateTmp = true;
      PrivateDevices = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
      SystemCallArchitectures = "native";
    };
  };
}
