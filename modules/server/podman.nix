_: {
  # Podman runtime for the quadlet-nix containers.
  virtualisation.podman = {
    enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  environment = {
    # Persist container storage (images, layers) across reboots.
    persistence."/persist".directories = [
      "/var/lib/containers"
    ];
  };
}
