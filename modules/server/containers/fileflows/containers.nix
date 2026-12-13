_: {
  environment.etc = {
    "containers/systemd/fileflows-proxy.network".text = ''
      [Network]
      NetworkName=fileflows-proxy
      Internal=true
    '';

    "containers/systemd/fileflows.network".text = ''
      [Network]
      NetworkName=fileflows

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/fileflows.container".text = ''
      [Unit]
      Description=FileFlows - file processing
      After=network-online.target

      [Container]
      Image=docker.io/revenz/fileflows:latest
      ContainerName=fileflows
      Network=fileflows.network
      Network=fileflows-proxy.network
      Volume=/persist/fileflows/data:/app/Data
      Volume=/persist/fileflows/logs:/app/Logs
      Volume=/persist/fileflows/temp:/temp
      Volume=/downloads:/downloads
      Volume=/media:/media
      Environment=TZ=Europe/Paris
      Environment=TempPathHost=/persist/fileflows/temp
      AddDevice=nvidia.com/gpu=all
      Environment=NVIDIA_DRIVER_CAPABILITIES=compute,video,utility
      Environment=NVIDIA_VISIBLE_DEVICES=all

      [Service]
      Restart=always
      RestartSec=5

      # No [Install] (2026-12-13): crash-looped (132 restarts, re-pulling the
      # image each cycle) and holds a GPU device — immich-ML gets the GPU
      # exclusively. Fix the crash loop first, then re-enable deliberately.
    '';
  };
}
