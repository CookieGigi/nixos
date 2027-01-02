_: {
  networking.firewall = {
    allowedTCPPorts = [53];
    allowedUDPPorts = [53];
    # DoT (853/tcp) scoped to the home LAN — the TLS listener should not be
    # reachable from outside it (port 53's global opening is pre-existing).
    # iptables backend (server default), nixos-fw chain — same pattern as
    # restic-server.nix's LAN scoping of 8200.
    extraCommands = ''
      iptables -A nixos-fw -s 192.168.1.0/24 -p tcp --dport 853 -j ACCEPT
    '';
  };
}
