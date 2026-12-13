{
  environment.etc = {
    "containers/systemd/jellyfin.network".text = ''
      [Network]
      NetworkName=jellyfin
    '';
  };

  virtualisation.quadlet.containers.jellyfin = {
    unitConfig = {
      Description = "Jellyfin media server";
      Wants = ["network-online.target"];
      After = ["network-online.target"];
      RequiresMountsFor = "/persist/jellyfin /srv/sync/81_VIDEO /media/music";
    };
    containerConfig = {
      image = "docker.io/jellyfin/jellyfin:latest";
      name = "jellyfin";
      networks = ["jellyfin.network"];
      user = "407";
      group = "200";
      volumes = [
        "/persist/jellyfin/config:/config"
        "/persist/jellyfin/cache:/cache"
        "/srv/sync/81_VIDEO:/media/videos:ro"
        "/media/music:/media/music:ro"
      ];
      environments.TZ = "Europe/Paris";
      dropCapabilities = ["all"];
      noNewPrivileges = true;
    };
    serviceConfig.RestartSec = 5;
  };
}
