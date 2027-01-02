{config, ...}: {
  networking.networkmanager.ensureProfiles = {
    profiles."Cencurut" = {
      connection = {
        id = "Cencurut";
        # Reuse the saved connection's identity instead of creating a duplicate.
        uuid = "2f1fecda-8f6f-4e37-8ba1-5262424a5eb8";
        type = "wifi";
        autoconnect = true;
        permissions = "";
        # Strict validated DNS-over-TLS on THIS link only (nm-settings
        # connection.dns-over-tls: 2 = yes/strict). Per-link, so away-from-home
        # profiles keep their DHCP DNS untouched — the global resolved
        # DNSOverTLS stays off because links inherit it.
        dns-over-tls = 2;
      };
      wifi = {
        mode = "infrastructure";
        ssid = "Cencurut";
      };
      wifi-security = {
        key-mgmt = "wpa-psk";
        # Supplied by the system nm-file-secret-agent, not a desktop keyring.
        psk-flags = "1";
      };
      ipv4 = {
        method = "auto";
        # Ignore DHCP-provided DNS (router/ISP) so this link resolves only
        # through blocky. The '#hostname' suffix (nm-settings ipv4.dns syntax)
        # is the DoT server name resolved validates the certificate against.
        # Semicolon-joined string, not a list: the ensureProfiles INI
        # generator (pkgs.formats.ini default) cannot render list values.
        ignore-auto-dns = true;
        dns = "192.168.1.49#blocky.cookiegigi.com;";
      };
      ipv6 = {
        method = "auto";
        ignore-auto-dns = true;
      };
    };

    secrets.entries = [
      {
        file = config.sops.secrets."wifi-home-password".path;
        key = "psk";
        matchId = "Cencurut";
        # Secret requests use D-Bus names, not the keyfile aliases above.
        matchSetting = "802-11-wireless-security";
        matchType = "802-11-wireless";
      }
    ];
  };

  sops = {
    secrets = {
      "wifi-home-password" = {
      };
    };
  };
}
