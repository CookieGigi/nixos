{config, ...}: {
  # DoT certificate for blocky.cookiegigi.com — Let's Encrypt via Cloudflare
  # DNS-01, reusing the zone token Caddy already uses (sops secret
  # cloudflare-dnszone-token, declared in ../caddy/sops.nix). Publicly
  # trusted, so xps's strict per-link DoT validates against the system trust
  # store — no local CA, no trust-store changes, no cert material in sops.
  security.acme = {
    acceptTerms = true;
    certs."blocky.cookiegigi.com" = {
      dnsProvider = "cloudflare";
      environmentFile = config.sops.templates."blocky-acme-env".path;
      # Cert files land acme:blocky 0640 (module chmod/chown) — group blocky
      # matches the container's keep-id gid 53 (users.nix).
      group = "blocky";
      # Restart blocky on renewal so it picks up the new cert.
      reloadServices = ["blocky.service"];
      # The ACME state dirs are 0750 acme:* — not traversable by the
      # container process. postRun (root, on every issuance/renewal, cwd is
      # the cert dir) copies the live pair into the blocky-owned persisted
      # dir the quadlet mounts at /certs:ro.
      postRun = ''
        mkdir -p /persist/blocky/certs
        cp fullchain.pem key.pem /persist/blocky/certs/
        chown blocky:blocky /persist/blocky/certs /persist/blocky/certs/fullchain.pem /persist/blocky/certs/key.pem
        chmod 0750 /persist/blocky/certs
        chmod 0640 /persist/blocky/certs/fullchain.pem /persist/blocky/certs/key.pem
      '';
    };
  };

  # lego reads CLOUDFLARE_DNS_API_TOKEN from the cert service's
  # EnvironmentFile (loaded by PID 1 as root, so 0400 root is fine even
  # though the service runs as the acme user).
  sops.templates."blocky-acme-env" = {
    content = ''
      CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder."cloudflare-dnszone-token"}
    '';
    path = "/run/secrets/blocky-acme-env";
    mode = "0400";
  };
}
