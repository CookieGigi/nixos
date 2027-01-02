{
  # UPower for battery monitoring
  services.upower.enable = true;

  # NetworkManager for desktop networking
  networking = {
    networkmanager = {
      enable = true;
      dns = "systemd-resolved";
    };
    hosts = {
      # blocky customDNS names (modules/server/containers/blocky/container.nix).
      # cookiegigi.com is DNSSEC-signed, so blocky's unsigned local answers can
      # never pass resolved's fail-closed validation (DNSSEC=true): resolve
      # these via /etc/hosts, which bypasses DNS entirely. Keep in sync with
      # the customDNS mapping.
      "192.168.1.49" = [
        "auth.cookiegigi.com"
        "llama-cpp.cookiegigi.com"
        "search.cookiegigi.com"
        "docling.cookiegigi.com"
        "photo.cookiegigi.com"
        "zot.cookiegigi.com"
        "blocky.cookiegigi.com"
        "grafana.cookiegigi.com"
        "bookorbit.cookiegigi.com"
        "homeassistant.cookiegigi.com"
        "openwebui.cookiegigi.com"
        "paperless.cookiegigi.com"
        "jellyfin.cookiegigi.com"
        "restic.cookiegigi.com"
      ];
    };
  };
  services.resolved = {
    enable = true;
    settings.Resolve = {
      # LLMNR/mDNS are LAN-multicast name protocols: xps both asks and answers
      # neighbor-name queries (any LAN host can race-answer = spoofing vector)
      # and broadcasts its hostname. No consumer exists repo-wide (no avahi,
      # no .local references; the only mDNS user is server-side HA discovery,
      # unaffected by xps settings).
      LLMNR = false;
      MulticastDNS = false;
      # Fail-closed DNSSEC validation. Viable empirically (2027-01-02): RRSIGs
      # survive every resolver in the set (router, ISP IPv6, link-local, blocky
      # direct — dig +dnssec sigok.verteiltesysteme.net). Inherited by
      # away-from-home links too (accepted risk; escape hatch:
      # resolvectl dnssec <link> no).
      DNSSEC = true;
      # DoT is deliberately NOT set globally: the global setting is inherited
      # by every link, and strict globally would break away-from-home wifi
      # whose DHCP resolver lacks DoT. Strict validated DoT is configured
      # per-link on the home profile instead (wifi-home.nix:
      # connection.dns-over-tls=2 + ipv4.dns ip#hostname).
      # The blocky resolver moved out of this global list into that per-link
      # profile, so the global scope keeps no plaintext path to it.
      # FallbackDNS: 9.9.9.9 is unreachable from FR networks (quad9 withdrew,
      # see TODO blocky item) — replaced with 1.0.0.1.
      FallbackDNS = ["1.1.1.1" "1.0.0.1"];
    };
  };

  # Enable OpenGL/Vulkan (64-bit only — 32-bit is desktop/gaming-specific)
  hardware.graphics = {
    enable = true;
  };
  # 32-bit OpenGL/Vulkan support (required for Proton/Wine gaming)
  hardware.graphics.enable32Bit = true;

  # Add user to networkmanager group
  users.users.cookiegigi.extraGroups = ["networkmanager"];

  # Persist NetworkManager connections
  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      "/etc/NetworkManager/system-connections"
    ];
  };
}
