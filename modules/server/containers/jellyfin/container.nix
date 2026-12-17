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
      RequiresMountsFor = "/persist/jellyfin /srv/sync/81_VIDEO";
    };
    containerConfig = {
      image = "docker.io/jellyfin/jellyfin:12.4";
      name = "jellyfin";
      networks = ["jellyfin.network"];
      user = "407";
      group = "200";
      volumes = [
        "/persist/jellyfin/config:/config"
        "/persist/jellyfin/cache:/cache"
        "/srv/sync/81_VIDEO:/media/videos:ro"
      ];
      environments.TZ = "Europe/Paris";
      dropCapabilities = ["all"];
      noNewPrivileges = true;
    };
    # Bounded like the immich-ML/llama incident fix: post-restart library
    # scans spawn parallel ffmpeg thumbnail/trickplay extractors
    # (-threads 0 each) — the 2026-12-17 post-switch scan flooded the
    # run queue to load ~200 and starved sshd before these caps existed.
    serviceConfig = {
      CPUQuota = "400%";
      MemoryMax = "6G";
      RestartSec = 5;
    };
  };
}
