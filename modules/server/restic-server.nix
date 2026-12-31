{
  # Restic REST server — xps backup target behind Caddy HTTPS
  # (restic.cookiegigi.com, docs/restic-backup.md). The stock NixOS module
  # runs a hardened, socket-activated unit as a dedicated `restic` user; the
  # repo lives on the /backup cold tier (HDD behind medialuks). Two auth
  # layers: Basic Auth (bcrypt htpasswd from sops, encrypted in transit from
  # xps to Caddy) and restic's own client-side repo password — a stolen disk
  # alone is not enough to read or destroy snapshots.
  services.restic.server = {
    enable = true;
    # Socket-activated on the internal proxy gateway; only Caddy can reach it.
    listenAddress = "10.89.100.1:8200";
    dataDir = "/backup/xps-restic";
    htpasswd-file = "/run/secrets/restic-htpasswd";
    # appendOnly stays off: the laptop runs `forget --prune` on this repo
    # (weekly 8 / monthly 12 / yearly 3). The Filen cloud repo copy is the
    # deletion-resistant third copy.
  };

  # Caddy shares this internal network as 10.89.100.2; Grafana uses the same
  # host-backend pattern. Order the socket after the gateway exists.
  systemd.sockets.restic-rest-server = {
    requires = ["home-assistant-proxy-network.service"];
    after = ["home-assistant-proxy-network.service"];
  };

  # Close direct LAN access to 8200. Only Caddy may reach the backend; xps
  # uses https://restic.cookiegigi.com with a public CA and private_only.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s 10.89.100.2 -p tcp --dport 8200 -j ACCEPT
  '';
}
