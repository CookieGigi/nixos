{
  # Restic REST server — xps backup target (docs/restic-backup.md).
  # The stock NixOS module runs a hardened, socket-activated unit as a
  # dedicated `restic` user; the repo lives on the /backup cold tier
  # (HDD behind medialuks). Two auth layers: HTTP basic (bcrypt htpasswd
  # from sops) and restic's own client-side repo password — a stolen disk
  # alone is not enough to read or destroy snapshots.
  services.restic.server = {
    enable = true;
    # Socket-activated; the module asserts a bare port, not host:port.
    listenAddress = "8200";
    dataDir = "/backup/xps-restic";
    htpasswd-file = "/run/secrets/restic-htpasswd";
    # appendOnly stays off: the laptop runs `forget --prune` on this repo
    # (weekly 8 / monthly 12 / yearly 3). The Filen cloud repo copy is the
    # deletion-resistant third copy.
  };

  # LAN-only. Opened on the physical NIC so the laptop reaches it directly
  # when home; not published through the Cloudflare tunnel, not reachable
  # from the container bridges.
  networking.firewall.interfaces.enp42s0.allowedTCPPorts = [8200];
}
