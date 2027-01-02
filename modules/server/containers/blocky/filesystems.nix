_: {
  systemd.tmpfiles.rules = [
    "d /persist/blocky 0700 blocky blocky -"
    # DoT cert drop dir — populated by the ACME postRun (acme.nix), mounted
    # into the blocky container at /certs:ro.
    "d /persist/blocky/certs 0750 blocky blocky -"
  ];

  # ACME state (account key, lego certificates dir, minica CA) must survive
  # reboots — the server root is tmpfs; without this every boot would
  # re-issue certs (rate limits) and re-run the postRun copy.
  environment.persistence."/persist".directories = [
    "/var/lib/acme"
  ];
}
