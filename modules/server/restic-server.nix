{lib, ...}: {
  # Restic REST server — xps backup target behind Caddy HTTPS
  # (restic.cookiegigi.com, docs/restic-backup.md). The stock NixOS module
  # runs a hardened, socket-activated unit as a dedicated `restic` user; the
  # repo lives on the /backup cold tier (HDD behind medialuks). Two auth
  # layers: Basic Auth (bcrypt htpasswd from sops, encrypted in transit from
  # xps to Caddy) and restic's own client-side repo password — a stolen disk
  # alone is not enough to read or destroy snapshots.
  #
  # Trust boundary (2026-12-31): REST clients are append-only. Root-side
  # xps-restic-maintenance receives the repo password for direct local
  # forget/prune, so server root can decrypt xps backups; this is the accepted
  # tradeoff for automated retention (docs/restic-backup.md).
  services.restic.server = {
    enable = true;
    # Socket-activated on the internal proxy gateway; only Caddy can reach it.
    listenAddress = "10.89.100.1:8200";
    # Parent data directory; the REST URL /xps selects subdirectory xps/.
    dataDir = "/backup/xps-restic";
    htpasswd-file = "/run/secrets/restic-htpasswd";
    # xps can create but not delete snapshots through REST. The root-side
    # xps-restic-maintenance timer runs forget/prune directly on dataDir;
    # append-only still permits restic's lock-file cleanup (verified with
    # rest-server 0.15.0), while snapshot/data DELETE requests get HTTP 403.
    appendOnly = true;
    # Shared with root-side maintenance (root:restic). The restic group has
    # no other members; the repo password stays root-only. Existing repos
    # need the one-time chmod documented in docs/restic-backup.md.
    extraFlags = ["--group-accessible-repos"];
  };

  # The stock 0027 mask would drop group write. 0007 matches rest-server's
  # group-accessible 0660/0770 modes and restic local's derived modes.
  systemd.services.restic-rest-server.serviceConfig.UMask = lib.mkForce "0007";

  # The stock module sets restic's home to dataDir with createHome=true, and
  # activation reapplies homeMode on every switch. Keep the data directory
  # root from being reset to 0700 after the group-access migration.
  users.users.restic.homeMode = "0770";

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
