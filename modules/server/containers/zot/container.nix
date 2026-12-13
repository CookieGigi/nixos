{config, ...}: {
  environment.etc = {
    "containers/systemd/zot.network".text = ''
      [Network]
      NetworkName=zot

      [Install]
      WantedBy=multi-user.target
    '';

    "containers/systemd/zot.container".text = ''
      [Unit]
      Description=Zot OCI registry
      After=network-online.target

      [Container]
      Image=ghcr.io/project-zot/zot:v2.1.24
      ContainerName=zot
      Network=zot.network
      # Keep bootstrap and pull-through mirrors local; Caddy uses zot.network.
      PublishPort=127.0.0.1:5050:5000
      # The OIDC login flow resolves the issuer like LAN clients do: through
      # the Caddy front door, not container DNS or the loopback listener.
      AddHost=auth.cookiegigi.com:192.168.1.49
      Volume=${config.sops.templates."zot-config.json".path}:/etc/zot/config.json:ro
      Volume=${config.sops.secrets."zot-htpasswd".path}:/run/secrets/zot-htpasswd:ro
      Volume=/persist/zot/registry:/var/lib/registry
      UserNS=keep-id:uid=50,gid=50
      Environment=TZ=Europe/Paris

      [Service]
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
}
