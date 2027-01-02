_: {
  # NM 1.58 strips the #hostname from ipv4.dns before pushing DNS servers to
  # systemd-resolved (proven live 2027-01-02: resolved received bare
  # 192.168.1.49 + DoT strict → cert hostname mismatch → no DNS at all).
  # This NM dispatcher script re-pushes the server list WITH the SNI name and
  # strict mode on every Cencurut activation/renew. Dispatcher scripts run as
  # root on connection events; resolvectl accepts the ip#SNI syntax
  # (resolvectl(1): "address%ifname#SNI").
  #
  # The profile itself falls back to opportunistic DoT (wifi-home.nix), so if
  # this script ever fails or NM changes behavior, the link degrades to
  # encrypted-unauthenticated instead of no DNS.
  environment.etc."NetworkManager/dispatcher.d/90-cencurut-dot-strict" = {
    mode = "0755";
    text = ''
      #!/bin/sh
      # Re-push DoT server name + strict mode for the Cencurut profile.
      # NM strips the #hostname from ipv4.dns before pushing to resolved.
      case "$2" in
        up|dhcp4-change|dhcp6-change|ipv4-change|ipv6-change|connectivity-change) ;;
        *) exit 0 ;;
      esac
      [ "$CONNECTION_ID" = "Cencurut" ] || [ "$CONNECTION_UUID" = "2f1fecda-8f6f-4e37-8ba1-5262424a5eb8" ] || exit 0
      IFACE="$1"
      RESOLVECTL=/run/current-system/sw/bin/resolvectl
      "$RESOLVECTL" dns "$IFACE" '192.168.1.49#blocky.cookiegigi.com'
      "$RESOLVECTL" dnsovertls "$IFACE" yes
    '';
  };
}
