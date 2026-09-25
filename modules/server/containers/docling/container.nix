{
  environment.etc."containers/systemd/docling.container".text = ''
    [Unit]
    Description=Docling document extraction service
    After=network-online.target caddy-network.service
    Requires=caddy-network.service

    [Container]
    Image=ghcr.io/docling-project/docling-serve-cpu:latest
    ContainerName=docling
    Network=caddy.network
    User=1001
    Group=0
    Environment=DOCLING_SERVE_ENABLE_UI=true
    DropCapability=all
    NoNewPrivileges=true

    [Service]
    Restart=always
    RestartSec=5

    [Install]
    WantedBy=multi-user.target
  '';
}
